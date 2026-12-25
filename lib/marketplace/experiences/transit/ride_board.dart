import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/theme/merchant_identity.dart';
// =============================================================================
// RIDE: THE DEPARTURE BOARD
//
// What a passenger sees when they want a coach. It is built like a station
// board, not a shop: where from, where to, which day, and then the
// departures of that day in the order they leave.
//
//   • The UPPER panel follows the mode (white in light, near-black in dark):
//     the route ticket (from, to, a swap) and the date strip. Each day on the
//     strip says how many departures still leave that day and the lowest cedi
//     fare, so the passenger can see a cheaper or emptier day at a glance.
//   • The LOWER area follows the member's card colour: the departures. Each
//     row reads like a timetable line: leaves, how long, arrives; then the
//     operator, the coach, the seats left and the fare in cedis. A coach that
//     is nearly full says so; a sold-out coach stays on the board, greyed,
//     because "sold out" is an answer too. Departures that have left are never
//     listed (the server hides them).
//
// The same board sits on an operator's own page (lower area of the store),
// narrowed to that operator by [RideQuery.businessProfileId].
//
// Money is cedis, exactly as the server sends it ("GH₵ 150.00"). A trip
// still priced in USDC says "Fare at booking" rather than show USDC here.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/ride_service.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:azaman/storefront/models/store_presentation.dart';

import 'ride_presentation.dart';
import 'ride_vehicle.dart';

import 'package:azaman/widgets/az_crate.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// The departures for a query (one day).
final rideDeparturesProvider = FutureProvider.autoDispose
    .family<List<RideDeparture>, RideQuery>(
      (ref, query) => ref.watch(rideServiceProvider).search(query),
    );

/// The date strip for a route (the day in the query is ignored: the strip
/// always starts today).
final rideDaysProvider = FutureProvider.autoDispose
    .family<List<RideDay>, RideQuery>((ref, query) {
      final today = rideToday(DateTime.now());
      return ref.watch(rideServiceProvider).days(query, start: today, days: 14);
    });

/// Towns for the pickers.
final ridePlacesProvider = FutureProvider.autoDispose<List<RidePlace>>(
  (ref) => ref.watch(rideServiceProvider).places(),
);

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Tue 24 Dec".
String rideDayLabel(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// "Thu 24 Dec, 06:00 Ghana time". Ghana keeps UTC all year, so this reads the
/// same on a phone set to any other time zone.
String rideGhanaTimeText(DateTime t) {
  final g = t.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${rideDayLabel(g)}, ${two(g.hour)}:${two(g.minute)} Ghana time';
}

// ── THE ROUTE TICKET (upper panel) ───────────────────────────────────────────

/// From, to and the swap, drawn as a ticket stub: two stops joined by a
/// dotted line. Tapping a stop opens the town picker.
class RideRouteTicket extends StatelessWidget {
  final RideQuery query;
  final AzamanColors colors;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onSwap;

  const RideRouteTicket({
    super.key,
    required this.query,
    required this.colors,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onSwap,
  });

  @override
  Widget build(BuildContext context) {
    final hc = MediaQuery.highContrastOf(context);
    Widget stop({
      required String label,
      required String? value,
      required String hint,
      required VoidCallback onTap,
      required bool start,
      required Key key,
    }) {
      return Semantics(
        button: true,
        label: '$label: ${value ?? hint}',
        excludeSemantics: true,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: Center(
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: start ? BoxShape.circle : BoxShape.rectangle,
                        borderRadius: start ? null : BorderRadius.circular(2),
                        color: start ? null : colors.textPrimary,
                        border: Border.all(color: colors.textPrimary, width: 2),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: hc ? colors.textPrimary : colors.textTertiary,
                          fontSize: AzText.sizeLabel,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value ?? hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: value == null
                              ? colors.textSecondary
                              : colors.textPrimary,
                          fontSize: AzText.sizeTitle,
                          fontWeight: value == null
                              ? FontWeight.w500
                              : FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: hc ? colors.textPrimary : colors.divider,
          width: hc ? 1.2 : 0.8,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Stack(
              children: [
                // The dotted line between the two stops.
                Positioned(
                  left: 4 + 8,
                  top: 36,
                  bottom: 36,
                  child: CustomPaint(
                    size: const Size(2, double.infinity),
                    painter: _DottedLine(colors.textTertiary),
                  ),
                ),
                Column(
                  children: [
                    stop(
                      key: const Key('ride-from'),
                      label: 'FROM',
                      value: query.from,
                      hint: 'Any town',
                      onTap: onPickFrom,
                      start: true,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 30),
                      child: Divider(
                        height: 1,
                        thickness: 0.6,
                        color: colors.divider,
                      ),
                    ),
                    stop(
                      key: const Key('ride-to'),
                      label: 'TO',
                      value: query.to,
                      hint: 'Any town',
                      onTap: onPickTo,
                      start: false,
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('ride-swap'),
            tooltip: 'Swap from and to',
            onPressed: query.from == null && query.to == null
                ? null
                : () {
                    AzamanHaptics.nav();
                    onSwap();
                  },
            icon: Icon(
              HugeIconsStroke.arrowDataTransferVertical,
              color: colors.textPrimary,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}

class _DottedLine extends CustomPainter {
  final Color color;
  _DottedLine(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var y = 0.0; y < size.height; y += 6) {
      canvas.drawLine(Offset(1, y), Offset(1, y + 1), paint);
    }
  }

  @override
  bool shouldRepaint(_DottedLine old) => old.color != color;
}

// ── THE DATE STRIP (upper panel) ─────────────────────────────────────────────

/// Fourteen days from today. Each day: weekday, date, and either the lowest
/// cedi fare, the number of departures, or "None".
class RideDateStrip extends StatelessWidget {
  final List<RideDay> days;
  final DateTime selected;
  final AzamanColors colors;
  final ValueChanged<DateTime> onSelect;

  const RideDateStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.colors,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final hc = MediaQuery.highContrastOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final selKey = rideDayKey(selected);
    return SizedBox(
      height: 84 + 64 * (scale - 1).clamp(0, double.infinity),
      child: ListView.separated(
        key: const Key('ride-date-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final d = days[i];
          final on = rideDayKey(d.date) == selKey;
          final none = d.departures == 0;
          final fg = on ? colors.background : colors.textPrimary;
          final sub = on
              ? colors.background
              : (none && !hc ? colors.textTertiary : colors.textSecondary);
          final note = none
              ? 'None'
              : (rideFareText(d.fromGhs) != null
                    ? rideFareText(d.fromGhs)!.replaceFirst('.00', '')
                    : '${d.departures} left');
          return Semantics(
            button: true,
            selected: on,
            label:
                '${rideDayLabel(d.date)}, ${none ? 'no departures' : '${d.departures} departures${d.fromGhs == null ? '' : ', from ${rideFareText(d.fromGhs)}'}'}',
            excludeSemantics: true,
            child: GestureDetector(
              key: Key('ride-day-${rideDayKey(d.date)}'),
              onTap: () {
                AzamanHaptics.selection();
                onSelect(d.date);
              },
              child: AnimatedContainer(
                // A font change takes effect immediately. Do not tween from
                // the previous, narrower width while the new text is laid out.
                key: ValueKey(scale),
                duration: AzMotion.duration(
                  context,
                  const Duration(milliseconds: 180),
                ),
                width: 70 * scale.clamp(1, double.infinity),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: on ? colors.textPrimary : colors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: on
                        ? colors.textPrimary
                        : (hc ? colors.textPrimary : colors.divider),
                    width: hc ? 1.2 : 0.8,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      i == 0 ? 'Today' : _weekdays[d.date.weekday - 1],
                      style: TextStyle(
                        color: sub,
                        fontSize: AzText.sizeLabel,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${d.date.day}',
                      style: TextStyle(
                        color: fg,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        fontFeatures: AzText.tabular,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: sub,
                        fontSize: AzText.sizeCaption,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AzText.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── ONE DEPARTURE (lower area) ───────────────────────────────────────────────

class RideDepartureRow extends StatelessWidget {
  final RideDeparture departure;
  final AzamanColors colors;
  final VoidCallback? onTap;

  /// Hide the operator line (on the operator's own page it is theirs).
  final bool showOperator;

  const RideDepartureRow({
    super.key,
    required this.departure,
    required this.colors,
    this.onTap,
    this.showOperator = true,
  });

  @override
  Widget build(BuildContext context) {
    final d = departure;
    final hc = MediaQuery.highContrastOf(context);
    final dim = !d.bookable;
    final ink = dim && !hc ? colors.textSecondary : colors.textPrimary;
    final soft = hc ? colors.textPrimary : colors.textSecondary;
    final duration = rideDurationText(d.durationMins);
    final fare = rideFareText(d.fromGhs);
    final stacked =
        MediaQuery.textScalerOf(context).scale(16) * 17 >
        MediaQuery.sizeOf(context).width - 40;

    final chips = <(String, Color)>[
      if (d.isBoarding) ('Boarding', colors.success),
      if (d.isDelayed)
        (
          d.delayReason == null || d.delayReason!.isEmpty
              ? 'Delayed'
              : 'Delayed · ${d.delayReason}',
          colors.warning,
        ),
      if (d.seats.soldOut)
        ('Sold out', colors.textTertiary)
      else if (d.seats.nearlyFull)
        (
          '${d.seats.left} seat${d.seats.left == 1 ? '' : 's'} left',
          colors.warning,
        )
      else
        ('${d.seats.left} seats left', soft),
      if (d.notBookableReason == 'NO_SEAT_MAP')
        ('Not bookable yet', colors.textTertiary),
    ];

    final label = [
      'Leaves ${rideClock(d.departureAt)} Ghana time',
      if (d.arrivalAt != null) 'arrives ${rideClock(d.arrivalAt!)}',
      ?duration,
      '${d.origin} to ${d.destination}',
      if (showOperator && d.operatorName != null) d.operatorName!,
      d.vehicleLabel,
      ...chips.map((c) => c.$1),
      fare == null ? 'fare at booking' : 'from $fare',
    ].join(', ');

    return Semantics(
      button: onTap != null && d.bookable,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            color: hc ? colors.textPrimary : d.operatorAccent ?? colors.divider,
            width: hc || d.operatorAccent != null ? 1.5 : 0.6,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('ride-departure-${d.id}'),
          onTap: onTap == null || !d.bookable
              ? null
              : () {
                  AzamanHaptics.nav();
                  onTap!();
                },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (stacked) ...[
                  for (final (time, town) in [
                    (rideClock(d.departureAt), d.origin),
                    (
                      d.arrivalAt == null ? '—' : rideClock(d.arrivalAt!),
                      d.destination,
                    ),
                  ])
                    Wrap(
                      spacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          time,
                          style: TextStyle(
                            color: ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            fontFeatures: AzText.tabular,
                          ),
                        ),
                        Text(
                          town,
                          style: TextStyle(
                            color: soft,
                            fontSize: AzText.sizeBody,
                          ),
                        ),
                      ],
                    ),
                  if (duration != null)
                    Text(duration, style: TextStyle(color: soft)),
                ] else ...[
                  // Leaves ── duration ── arrives
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        rideClock(d.departureAt),
                        style: TextStyle(
                          color: ink,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          fontFeatures: AzText.tabular,
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          // Keep both lines the same length. Only scale the vehicle
                          // and duration when the clocks leave too little room.
                          child: LayoutBuilder(
                            builder: (context, space) => Row(
                              children: [
                                Expanded(
                                  child: Container(height: 1.2, color: soft),
                                ),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: space.maxWidth,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          RideVehicle(
                                            type: d.vehicleType,
                                            make: d.vehicleMake,
                                            model: d.vehicleModel,
                                            photo: d.vehiclePhoto,
                                            accent: d.operatorAccent,
                                            name: d.operatorName,
                                            shortName: d.operatorLiveryName,
                                            ink: soft,
                                          ),
                                          if (duration != null)
                                            Text(
                                              duration,
                                              style: TextStyle(
                                                color: soft,
                                                fontSize: AzText.sizeCaption,
                                                fontWeight: FontWeight.w600,
                                                fontFeatures: AzText.tabular,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Container(height: 1.2, color: soft),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Text(
                        d.arrivalAt == null ? '—' : rideClock(d.arrivalAt!),
                        style: TextStyle(
                          color: ink,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          fontFeatures: AzText.tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          d.origin,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: soft,
                            fontSize: AzText.sizeBodyS,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          d.destination,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: soft,
                            fontSize: AzText.sizeBodyS,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Divider(
                    height: 1,
                    thickness: 0.6,
                    color: colors.divider,
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (showOperator) ...[
                      _OperatorMark(
                        logo: d.operatorLogoUrl,
                        accent: d.operatorAccent,
                        name: d.operatorName ?? d.routeName,
                        colors: colors,
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            showOperator
                                ? (d.operatorName ?? d.routeName)
                                : d.routeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: AzText.sizeBody,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            d.vehicleLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: soft,
                              fontSize: AzText.sizeBodyS,
                            ),
                          ),
                          if (d.isTesting) ...[
                            const SizedBox(height: 4),
                            TestingTag(ink: ink),
                          ],
                        ],
                      ),
                    ),
                    if (!stacked) ...[
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            fare == null ? 'Fare at booking' : 'from',
                            style: TextStyle(
                              color: soft,
                              fontSize: AzText.sizeCaption,
                            ),
                          ),
                          if (fare != null)
                            Text(
                              fare,
                              style: TextStyle(
                                color: ink,
                                fontSize: AzText.sizeBodyL,
                                fontWeight: FontWeight.w900,
                                fontFeatures: AzText.tabular,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
                if (stacked)
                  Text(
                    fare == null ? 'Fare at booking' : 'From $fare',
                    style: TextStyle(
                      color: ink,
                      fontSize: AzText.sizeBodyL,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (text, tone) in chips)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: hc ? colors.textPrimary : colors.divider,
                            width: 1,
                          ),
                        ),
                        // The tone is a dot; the words stay in the card's
                        // own ink, which reads on every card colour.
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: tone,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                text,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: AzText.sizeLabel,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The operator's initials on a squircle.
class _OperatorMark extends StatelessWidget {
  final String name;
  final AzamanColors colors;
  final Color? accent;
  final String? logo;
  const _OperatorMark({
    required this.name,
    required this.colors,
    this.accent,
    this.logo,
  });

  @override
  Widget build(BuildContext context) {
    final initials = merchantInitials(name);
    final fallback = Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: accent ?? colors.textPrimary,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: accent == null ? colors.background : merchantInk(accent!),
          fontSize: AzText.sizeBodyS,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    final uri = Uri.tryParse(logo ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return fallback;
    }
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox.square(
          dimension: 36,
          child: AzamanNetworkImage(
            imageUrl: uri.toString(),
            fit: BoxFit.cover,
            placeholder: (_, __) => fallback,
            errorWidget: (_, __, ___) => fallback,
          ),
        ),
      ),
    );
  }
}

// ── THE DEPARTURES OF ONE DAY ────────────────────────────────────────────────

/// The list for [query], with its loading, failure and empty states. Built
/// as a plain column so it can sit inside a page that already scrolls (the
/// operator's store page) or in a list.
class RideDepartureList extends ConsumerWidget {
  final RideQuery query;
  final AzamanColors colors;
  final void Function(RideDeparture departure) onOpen;
  final bool showOperator;

  /// The next day on the strip that has departures, offered when this one
  /// has none.
  final DateTime? nextDayWithDepartures;
  final ValueChanged<DateTime>? onJumpToDay;

  /// Arranges the loaded departures (never empty) in place of the crate.
  /// Loading, failure and empty days stay with this list.
  final Widget Function(List<RideDeparture> departures)? listBuilder;

  const RideDepartureList({
    super.key,
    required this.query,
    required this.colors,
    required this.onOpen,
    this.showOperator = true,
    this.nextDayWithDepartures,
    this.onJumpToDay,
    this.listBuilder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(rideDeparturesProvider(query));
    final textStyle = TextStyle(
      color: colors.textSecondary,
      fontSize: AzText.sizeBody,
    );
    return AnimatedSwitcher(
      duration: AzMotion.duration(context, const Duration(milliseconds: 200)),
      child: async.when(
        loading: () => Column(
          key: const ValueKey('ride-loading'),
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                height: 150,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(22),
                ),
              ),
          ],
        ),
        error: (e, _) => Padding(
          key: const ValueKey('ride-error'),
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Icon(HugeIconsStroke.alert02, color: colors.textPrimary),
              const SizedBox(height: 8),
              Text(
                'We could not load the departures.',
                style: textStyle.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('ride-retry'),
                onPressed: () => ref.invalidate(rideDeparturesProvider(query)),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
        data: (list) {
          if (list.isEmpty) {
            final next = nextDayWithDepartures;
            return Padding(
              key: const ValueKey('ride-empty'),
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  Icon(
                    HugeIconsStroke.bus01,
                    size: 32,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No departures left on ${rideDayLabel(query.day)}',
                    textAlign: TextAlign.center,
                    style: textStyle.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (next != null && onJumpToDay != null) ...[
                    const SizedBox(height: 10),
                    OutlinedButton(
                      key: const Key('ride-next-day'),
                      onPressed: () => onJumpToDay!(next),
                      child: Text('See ${rideDayLabel(next)}'),
                    ),
                  ],
                ],
              ),
            );
          }
          if (listBuilder != null) {
            return KeyedSubtree(
              key: ValueKey('ride-list-${rideDayKey(query.day)}'),
              child: listBuilder!(list),
            );
          }
          // The carousel's fixed-width tickets cannot hold enlarged times.
          // Use the same full cards so times and availability stay together.
          if (list.length > 1 &&
              MediaQuery.textScalerOf(context).scale(22) > 23) {
            return Column(
              key: ValueKey('ride-list-${rideDayKey(query.day)}'),
              children: [
                for (final trip in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: RideDepartureRow(
                      departure: trip,
                      colors: colors,
                      showOperator: showOperator,
                      onTap: () => onOpen(trip),
                    ),
                  ),
              ],
            );
          }
          if (list.length == 1) {
            return Padding(
              key: ValueKey('ride-list-${rideDayKey(query.day)}'),
              padding: const EdgeInsets.only(bottom: 12),
              child: RideDepartureRow(
                departure: list.single,
                colors: colors,
                showOperator: showOperator,
                onTap: () => onOpen(list.single),
              ),
            );
          }
          return RideDepartureCrate(
            key: ValueKey('ride-list-${rideDayKey(query.day)}'),
            departures: list,
            colors: colors,
            showOperator: showOperator,
            onOpen: onOpen,
          );
        },
      ),
    );
  }
}

// ── THE DEPARTURE CRATE ──────────────────────────────────────────────────────

/// The day's departures as times in a crate: flip sideways through them (the
/// side times lean away, each one that comes to the centre clicks) and the
/// centred departure's full row sits underneath. Tapping the centred time,
/// or its row, opens the seat map; a departure that cannot be booked can be
/// looked at but not opened. Opens on the first departure that can be booked.
class RideDepartureCrate extends StatefulWidget {
  final List<RideDeparture> departures;
  final AzamanColors colors;
  final bool showOperator;
  final void Function(RideDeparture departure) onOpen;

  const RideDepartureCrate({
    super.key,
    required this.departures,
    required this.colors,
    required this.showOperator,
    required this.onOpen,
  });

  @override
  State<RideDepartureCrate> createState() => _RideDepartureCrateState();
}

class _RideDepartureCrateState extends State<RideDepartureCrate> {
  late final AzCrateController _crate;
  late int _focused;

  @override
  void initState() {
    super.initState();
    final first = widget.departures.indexWhere((d) => d.bookable);
    _focused = first < 0 ? 0 : first;
    _crate = AzCrateController(initialIndex: _focused, viewportFraction: 0.3);
  }

  @override
  void dispose() {
    _crate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final focused =
        widget.departures[_focused.clamp(0, widget.departures.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AzCrate<RideDeparture>(
          key: const Key('ride-departure-crate'),
          controller: _crate,
          items: widget.departures,
          height: 104,
          maxTilt: 0.7,
          clearOnSelect: false,
          isSelectable: (d) => d.bookable,
          semanticLabelOf: (d) =>
              'Leaves ${rideClock(d.departureAt)} Ghana time'
              '${d.seats.soldOut ? ', sold out' : ''}',
          onFocusChanged: (i, _) => setState(() => _focused = i),
          onSelected: (_, d) => widget.onOpen(d),
          itemBuilder: (context, d, state) =>
              _DepartureStub(departure: d, colors: colors, on: state.isFocused),
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: AzMotion.duration(context, AzMotion.tokens(context).fast),
          child: Padding(
            key: ValueKey('ride-focused-${focused.id}'),
            padding: const EdgeInsets.only(bottom: 12),
            child: RideDepartureRow(
              departure: focused,
              colors: colors,
              showOperator: widget.showOperator,
              onTap: () => widget.onOpen(focused),
            ),
          ),
        ),
      ],
    );
  }
}

class _DepartureStub extends StatelessWidget {
  final RideDeparture departure;
  final AzamanColors colors;
  final bool on;

  const _DepartureStub({
    required this.departure,
    required this.colors,
    required this.on,
  });

  @override
  Widget build(BuildContext context) {
    final d = departure;
    final hc = MediaQuery.highContrastOf(context);
    final fg = on ? colors.background : colors.textPrimary;
    final sub = on
        ? colors.background.withValues(alpha: 0.8)
        : (hc ? colors.textPrimary : colors.textSecondary);
    final note = d.seats.soldOut
        ? 'Sold out'
        : d.isBoarding
        ? 'Boarding'
        : d.isDelayed
        ? 'Delayed'
        : '${d.seats.left} left';
    return ExcludeSemantics(
      child: Opacity(
        opacity: d.bookable || hc ? 1 : 0.5,
        child: Container(
          key: Key('ride-stub-${d.id}'),
          width: 92,
          height: 92,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: on ? colors.textPrimary : colors.card,
            border: d.operatorAccent == null
                ? null
                : Border.all(color: d.operatorAccent!, width: 1.5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AzVehicleImage.generic(
                livery: d.operatorAccent,
                type: d.vehicleType,
                make: d.vehicleMake,
                model: d.vehicleModel,
                width: 36,
                height: 24,
                placeholderColor: sub,
              ),
              Text(
                rideClock(d.departureAt),
                maxLines: 1,
                style: TextStyle(
                  color: fg,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: sub,
                  fontSize: AzText.sizeCaption,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── THE TOWN PICKER ──────────────────────────────────────────────────────────

/// Recognize only a pair of advertised places. Never send the sentence to
/// search or treat an unrecognized place as a verified destination.
({String from, String to})? rideRouteRequest(
  String input,
  List<RidePlace> places,
) {
  final text = input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final match = RegExp(
    r'^(?:(?:find (?:me )?)?(?:(?:the |a )?(?:next |nearest )?(?:bus|coach) )?from )?(.+?) to (.+?)\??$',
  ).firstMatch(text);
  if (match == null) return null;
  final names = {
    for (final p in places) p.name.trim().toLowerCase(): p.name.trim(),
  };
  final from = names[match[1]];
  final to = names[match[2]];
  if (from == null || to == null || from == to) return null;
  return (from: from, to: to);
}

/// A sheet listing the towns with departures; typing narrows it, and any
/// typed name can be used. Returns the town, '' for "Any town", or null
/// when dismissed.
Future<String?> showRideTownPicker(
  BuildContext context, {
  required String title,
  required AzamanColors colors,
  void Function(String, String)? onRoute,
  void Function(String, String)? onNext,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: colors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _TownPicker(
      title: title,
      colors: colors,
      onRoute: onRoute,
      onNext: onNext,
    ),
  );
}

class _TownPicker extends ConsumerStatefulWidget {
  final String title;
  final AzamanColors colors;
  final void Function(String, String)? onRoute;

  /// Asked for the next departure with seats on the typed route.
  final void Function(String, String)? onNext;
  const _TownPicker({
    required this.title,
    required this.colors,
    this.onRoute,
    this.onNext,
  });

  @override
  ConsumerState<_TownPicker> createState() => _TownPickerState();
}

class _TownPickerState extends ConsumerState<_TownPicker> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final places = ref.watch(ridePlacesProvider).valueOrNull ?? const [];
    final q = _text.text.trim().toLowerCase();
    final pair = widget.onRoute == null ? null : rideRouteRequest(q, places);
    bool looksLikeRoute(String value) =>
        widget.onRoute != null &&
        RegExp(r'\s+to\s+', caseSensitive: false).hasMatch(value);
    final isRoute = looksLikeRoute(q);
    void applyRoute({bool next = false}) {
      final current = rideRouteRequest(_text.text, places);
      if (current == null) return;
      Navigator.pop(context);
      (next ? widget.onNext : widget.onRoute)!(current.from, current.to);
    }

    final shown = q.isEmpty
        ? places
        : places.where((p) => p.name.toLowerCase().contains(q)).toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 8,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: AzText.sizeTitleL,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('ride-town-field'),
                controller: _text,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                onSubmitted: (v) {
                  if (looksLikeRoute(v)) {
                    applyRoute();
                    return;
                  }
                  if (v.trim().length >= 2) Navigator.pop(context, v.trim());
                },
                decoration: InputDecoration(
                  hintText: 'Town or Tamale to Accra',
                  filled: true,
                  fillColor: colors.surface,
                  prefixIcon: Icon(
                    HugeIconsStroke.location05,
                    color: colors.textSecondary,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.divider),
                  ),
                ),
                style: TextStyle(color: colors.textPrimary),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (pair != null) ...[
                      ListTile(
                        title: Text(
                          'Find trips from ${pair.from} to ${pair.to}',
                        ),
                        onTap: applyRoute,
                      ),
                      if (widget.onNext != null)
                        ListTile(
                          key: const Key('ride-next-request'),
                          title: const Text('Next departure with seats'),
                          subtitle: Text(
                            '${pair.from} to ${pair.to}, across the coming days',
                          ),
                          onTap: () => applyRoute(next: true),
                        ),
                    ] else if (isRoute)
                      const ListTile(
                        title: Text(
                          'Choose two different towns from the departure board.',
                        ),
                      ),
                    ListTile(
                      key: const Key('ride-town-any'),
                      title: Text(
                        'Any town',
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      onTap: () => Navigator.pop(context, ''),
                    ),
                    for (final p in shown)
                      ListTile(
                        title: Text(
                          p.name,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: Text(
                          '${p.departures}',
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontFeatures: AzText.tabular,
                          ),
                        ),
                        onTap: () => Navigator.pop(context, p.name),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── AN OPERATOR'S OWN PAGE ───────────────────────────────────────────────────

/// The lower area of a coach operator's store page: its departures, by day,
/// in place of a product shelf. A coach company sells seats on departures,
/// not items, so its page is a departure board, not the generic store frame.
class RideStoreBoard extends ConsumerStatefulWidget {
  final String businessProfileId;
  final AzamanColors colors;
  final void Function(RideDeparture departure) onOpen;

  /// Opens the full board (with from / to) for this operator.
  final VoidCallback onSeeAll;

  /// The day the board opens on; today when null (tests pin it).
  final DateTime? initialDay;

  /// The layout the operator published, or null for the standard board.
  final StorePresentation? presentation;

  /// The operator's colour for the `brand` palette; [colors]' accent when
  /// null.
  final Color? brand;

  const RideStoreBoard({
    super.key,
    required this.businessProfileId,
    required this.colors,
    required this.onOpen,
    required this.onSeeAll,
    this.initialDay,
    this.presentation,
    this.brand,
  });

  @override
  ConsumerState<RideStoreBoard> createState() => _RideStoreBoardState();
}

class _RideStoreBoardState extends ConsumerState<RideStoreBoard> {
  late RideQuery _query;

  /// The route chosen in the route layout, kept while the day changes.
  String? _route;

  void _selectDay(DateTime day) =>
      setState(() => _query = _query.copyWith(day: day));

  @override
  void initState() {
    super.initState();
    final now = widget.initialDay ?? rideToday(DateTime.now());
    _query = RideQuery(
      day: DateTime(now.year, now.month, now.day),
      businessProfileId: widget.businessProfileId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final days = ref.watch(rideDaysProvider(_query)).valueOrNull;
    final selectedKey = rideDayKey(_query.day);
    final next = days
        ?.where(
          (d) =>
              d.departures > 0 && rideDayKey(d.date).compareTo(selectedKey) > 0,
        )
        .map((d) => d.date)
        .firstOrNull;
    final design = widget.presentation;
    if (design != null) {
      final look = RideLook.of(
        context,
        design,
        brand: widget.brand ?? colors.accent,
        base: colors,
      );
      return RidePresentationFrame(
        key: const Key('ride-store-board'),
        look: look,
        dayLabel: rideDayLabel(_query.day),
        onSeeAll: widget.onSeeAll,
        dateStrip: days == null || days.isEmpty
            ? null
            : RideDateStrip(
                days: days,
                selected: _query.day,
                colors: look.bandColors,
                onSelect: _selectDay,
              ),
        departures: RideDepartureList(
          query: _query,
          colors: look.colors,
          onOpen: widget.onOpen,
          showOperator: false,
          nextDayWithDepartures: next,
          onJumpToDay: _selectDay,
          listBuilder: (list) => RidePresentationBody(
            look: look,
            departures: list,
            onOpen: widget.onOpen,
            selectedRoute: _route,
            onRoute: (route) => setState(() => _route = route),
          ),
        ),
      );
    }
    return Column(
      key: const Key('ride-store-board'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 8, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Departures',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: AzText.sizeTitleL,
                  fontWeight: FontWeight.w900,
                ),
              ),
              TextButton(
                key: const Key('ride-store-see-all'),
                onPressed: widget.onSeeAll,
                child: Text(
                  'Search routes',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (days != null && days.isNotEmpty)
          RideDateStrip(
            days: days,
            selected: _query.day,
            colors: colors,
            onSelect: _selectDay,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: RideDepartureList(
            query: _query,
            colors: colors,
            onOpen: widget.onOpen,
            showOperator: false,
            nextDayWithDepartures: next,
            onJumpToDay: _selectDay,
          ),
        ),
      ],
    );
  }
}
