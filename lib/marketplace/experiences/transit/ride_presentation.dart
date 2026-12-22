// =============================================================================
// RIDE PRESENTATION: the three layouts a coach operator can publish.
//
//   departures  a station board: large times, then where, arrival and fare
//   route       choose a route, see its two ends, then pick a departure
//   fleet       the vehicle first, then every departure with its own vehicle
//
// The presentation only arranges. Times, fares, seats, delays and vehicles
// come from the live departures. Lists always stay in the order the coaches
// leave: the operator's selection may choose which route opens first or which
// vehicle leads, but it never reorders the timetable. A departure that cannot
// be booked stays in place, says why, and does not open.
//
// The search answer names only where a coach starts and ends, so the route
// layout shows those two ends and says that stops between them are not shown.
//
// Optional styling changes the details: where a fare sits, the heading's face
// and a label over each departure. Only the fleet layout has pictures, so only
// there can they fade at the edges or be left out.
//
// RideStoreBoard owns the day, the loading, failure and empty states, and
// the way into the seat map; this file draws the page around them.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/widgets/store_detail_style.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

import 'ride_models.dart';
import 'ride_vehicle.dart';

// ── THE LOOK ─────────────────────────────────────────────────────────────────

const _tones = {
  'ink': Color(0xFF202330),
  'clay': Color(0xFF883619),
  'forest': Color(0xFF12483C),
  'plum': Color(0xFF64234D),
  'ocean': Color(0xFF174C72),
};

const _washes = {
  'ink': Color(0xFFE4E4EB),
  'clay': Color(0xFFFAE4CF),
  'forest': Color(0xFFDFEDE6),
  'plum': Color(0xFFF5E3ED),
  'ocean': Color(0xFFE2EDF5),
};

/// [color] darkened only as far as white words on it need.
Color _underWhite(Color color) {
  for (var i = 0; i < 20; i++) {
    final c = Color.lerp(color, Colors.black, i / 20)!;
    if (1.05 / (c.computeLuminance() + 0.05) >= 4.5) return c;
  }
  return Colors.black;
}

/// The operator's published settings, resolved to colours and sizes.
class RideLook {
  const RideLook._({
    required this.design,
    required this.tone,
    required this.wash,
    required this.colors,
    required this.bandColors,
  });

  factory RideLook.of(
    BuildContext context,
    StorePresentation design, {
    required Color brand,
    required AzamanColors base,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hc = MediaQuery.highContrastOf(context);
    final tone =
        _tones[design.palette] ?? _underWhite(brand.withValues(alpha: 1));
    final paper = dark ? const Color(0xFF151716) : const Color(0xFFFAF9F6);
    final ink = dark ? const Color(0xFFF3F2EE) : const Color(0xFF20231F);
    final quiet = hc
        ? ink
        : dark
        ? const Color(0xFFC6CAC5)
        : const Color(0xFF555B55);
    final wash = dark
        ? Color.lerp(paper, tone, 0.4)!
        : _washes[design.palette] ?? Color.lerp(Colors.white, tone, 0.12)!;
    final colors = base.copyWith(
      isDark: dark,
      background: paper,
      surface: paper,
      card: wash,
      divider: ink.withValues(alpha: 0.18),
      textPrimary: ink,
      textSecondary: quiet,
      textTertiary: quiet,
    );
    // The day strip sits on the band, so it takes the band's own colours.
    final bandColors = design.template == 'route'
        ? colors.copyWith(background: wash, surface: wash)
        : colors.copyWith(
            isDark: true,
            background: tone,
            surface: tone,
            divider: Colors.white54,
            textPrimary: Colors.white,
            textSecondary: Colors.white,
            textTertiary: Colors.white,
          );
    return RideLook._(
      design: design,
      tone: tone,
      wash: wash,
      colors: colors,
      bandColors: bandColors,
    );
  }

  final StorePresentation design;
  final Color tone, wash;

  /// For what sits on the page.
  final AzamanColors colors;

  /// For what sits on the heading band.
  final AzamanColors bandColors;

  Color get ink => colors.textPrimary;
  Color get quiet => colors.textSecondary;
  Color get band => bandColors.background;
  Color get bandInk => bandColors.textPrimary;

  double get gap => design.density == 'compact' ? 9 : 16;
  double get ratio => switch (design.media) {
    'portrait' => 4 / 5,
    'landscape' => 4 / 3,
    _ => 1,
  };

  StoreStyling? get styling => design.styling;
  bool get aligned => styling?.price == 'aligned';
  bool get noPhoto => styling?.photo == 'hidden';

  String get heading {
    final own = design.heading.trim();
    if (own.isNotEmpty) return own;
    return switch (design.template) {
      'route' => 'Plan your route',
      'fleet' => 'Meet your ride',
      _ => 'Departures',
    };
  }

  TextStyle text(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w500,
  }) => TextStyle(
    color: color ?? ink,
    fontSize: size,
    fontWeight: weight,
    height: 1.35,
    fontFeatures: AzText.tabular,
  );
}

bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) / 16 > 1.35;

// ── THE PAGE ─────────────────────────────────────────────────────────────────

/// The heading band, the day strip and the departures of the chosen day.
class RidePresentationFrame extends StatelessWidget {
  const RidePresentationFrame({
    super.key,
    required this.look,
    required this.dayLabel,
    required this.onSeeAll,
    required this.departures,
    this.dateStrip,
  });

  final RideLook look;

  /// The day shown, also when the day strip could not be loaded.
  final String dayLabel;
  final VoidCallback onSeeAll;
  final Widget? dateStrip;
  final Widget departures;

  @override
  Widget build(BuildContext context) {
    final poster = look.design.template == 'departures';
    final theme = Theme.of(context);
    return Theme(
      // The retry and next-day buttons sit on the template's own paper.
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: look.tone,
            foregroundColor: Colors.white,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: look.ink,
            side: BorderSide(color: look.quiet),
          ),
        ),
      ),
      child: Material(
        color: look.colors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: look.band,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, look.gap + 2, 16, 0),
                    child: Text(
                      '$dayLabel · Ghana time',
                      style: look.text(
                        AzText.sizeBodyS,
                        color: look.bandColors.textSecondary,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Semantics(
                      header: true,
                      child: Text(
                        look.heading,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.4),
                        style: storeHeading(
                          TextStyle(
                            color: look.bandInk,
                            fontSize: poster ? AzText.sizeHero : 26,
                            fontWeight: FontWeight.w900,
                            letterSpacing: poster ? -1.6 : -0.6,
                            height: 1.06,
                          ),
                          look.styling,
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: TextButton(
                        key: const Key('ride-store-see-all'),
                        onPressed: onSeeAll,
                        style: TextButton.styleFrom(
                          foregroundColor: look.bandInk,
                          minimumSize: const Size(48, 48),
                        ),
                        child: const Text(
                          'Search routes',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  // The strip has a fixed height with no room for larger
                  // words; the chosen day above follows the reader's size.
                  if (dateStrip != null)
                    MediaQuery.withNoTextScaling(child: dateStrip!),
                  SizedBox(height: look.gap),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, look.gap, 16, look.gap),
              child: departures,
            ),
          ],
        ),
      ),
    );
  }
}

/// The day's departures, arranged by the published template. [departures] is
/// never empty: the board shows its own empty state.
class RidePresentationBody extends StatelessWidget {
  const RidePresentationBody({
    super.key,
    required this.look,
    required this.departures,
    required this.onOpen,
    required this.selectedRoute,
    required this.onRoute,
  });

  final RideLook look;
  final List<RideDeparture> departures;
  final ValueChanged<RideDeparture> onOpen;

  /// The route the passenger chose; kept by the board so it survives a
  /// change of day.
  final String? selectedRoute;
  final ValueChanged<String> onRoute;

  @override
  Widget build(BuildContext context) {
    final list = [...departures]
      ..sort((a, b) => a.departureAt.compareTo(b.departureAt));
    return switch (look.design.template) {
      'route' => _Route(this, list),
      'fleet' => _Fleet(this, list),
      _ => _Departures(this, list),
    };
  }
}

// ── WHAT A DEPARTURE SAYS ────────────────────────────────────────────────────

/// One route as the passenger reads it: the same two ends, however they were
/// typed.
String rideRouteKey(RideDeparture d) =>
    '${d.origin.trim().toLowerCase()}\n${d.destination.trim().toLowerCase()}';

String _place(String value) => value.trim().isEmpty ? '—' : value.trim();

String _fare(RideDeparture d) {
  final fare = rideFareText(d.fromGhs);
  return fare == null ? 'Fare at booking' : 'From $fare';
}

/// "Coach", as the operator recorded it. Nothing when the type is not known.
String _kind(RideDeparture d) {
  final t = (d.vehicleType ?? '').trim().replaceAll('_', ' ');
  if (t.isEmpty || t == 'null') return '';
  return t[0].toUpperCase() + t.substring(1).toLowerCase();
}

bool _hasPhoto(RideDeparture d) {
  final photo = Uri.tryParse(d.vehiclePhoto ?? '');
  return photo?.scheme == 'https' && photo!.host.isNotEmpty;
}

/// A title with the fare at the far edge, or under it when both do not fit.
Widget _titleAndFare(Widget title, Widget fare) => SizedBox(
  width: double.infinity,
  child: Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: 12,
    runSpacing: 2,
    children: [title, fare],
  ),
);

/// "Arrives 10:30", with the day when the coach arrives after midnight in
/// Ghana. An unknown arrival is a dash.
String _arrival(RideDeparture d) {
  final arrival = d.arrivalAt;
  if (arrival == null) return 'Arrives —';
  final nights = rideToday(arrival).difference(rideToday(d.departureAt)).inDays;
  final later = switch (nights) {
    1 => ' next day',
    > 1 => ' after $nights days',
    _ => '',
  };
  return 'Arrives ${rideClock(arrival)}$later';
}

List<(String, Color)> _statuses(RideDeparture d, AzamanColors colors) {
  final reason = d.delayReason?.trim() ?? '';
  final seats = '${d.seats.left} seat${d.seats.left == 1 ? '' : 's'} left';
  return [
    if (d.isBoarding) ('Boarding', colors.success),
    if (d.isDelayed)
      (reason.isEmpty ? 'Delayed' : 'Delayed · $reason', colors.warning),
    if (d.seats.soldOut)
      ('Sold out', colors.textTertiary)
    else if (!d.bookable)
      (
        d.notBookableReason == 'NO_SEAT_MAP'
            ? 'Not bookable yet'
            : 'Not bookable',
        colors.textTertiary,
      )
    else
      (seats, d.seats.nearlyFull ? colors.warning : colors.textSecondary),
  ];
}

String _spoken(RideDeparture d, AzamanColors colors) => [
  'Leaves ${rideClock(d.departureAt)} Ghana time',
  _arrival(d).replaceFirst('—', 'time unknown'),
  ?rideDurationText(d.durationMins),
  '${_place(d.origin)} to ${_place(d.destination)}',
  d.vehicleLabel,
  for (final (text, _) in _statuses(d, colors)) text,
  _fare(d),
  if (d.bookable) 'choose seats',
].join(', ');

/// One press target for a departure. It opens the seat map, or nothing at all
/// when the server says the departure cannot be booked.
class _Open extends StatelessWidget {
  const _Open(this.view, this.departure, {required this.child, this.radius});

  final RidePresentationBody view;
  final RideDeparture departure;
  final Widget child;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final d = departure;
    final open = d.bookable
        ? () {
            AzamanHaptics.nav();
            view.onOpen(d);
          }
        : null;
    return Semantics(
      container: true,
      button: true,
      enabled: d.bookable,
      label: _spoken(d, view.look.colors),
      onTap: open,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('ride-departure-${d.id}'),
          borderRadius: radius == null ? null : BorderRadius.circular(radius!),
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.look, this.departure);

  final RideLook look;
  final RideDeparture departure;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 2,
    children: [
      for (final (text, tone) in _statuses(departure, look.colors))
        Text.rich(
          TextSpan(
            children: [
              // The tone is a dot; the words keep the page's own ink.
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: tone,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              TextSpan(text: text),
            ],
          ),
          style: look.text(AzText.sizeBodyS, weight: FontWeight.w700),
        ),
    ],
  );
}

class _Rule extends StatelessWidget {
  const _Rule(this.look);
  final RideLook look;

  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, thickness: 1, color: look.colors.divider);
}

/// A timetable line: when it leaves (or [leading]), then what the passenger
/// compares. With large text the parts stack instead of squeezing.
class _Line extends StatelessWidget {
  const _Line(
    this.view,
    this.departure, {
    required this.index,
    required this.title,
    required this.leading,
    this.details = const [],
  });

  final RidePresentationBody view;
  final RideDeparture departure;

  /// Its place in the list, from zero.
  final int index;
  final String title;
  final Widget? leading;
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    final look = view.look;
    final d = departure;
    final ink = d.bookable ? look.ink : look.quiet;
    final duration = rideDurationText(d.durationMins);
    final name = Text(
      title,
      style: look.text(AzText.sizeBodyL, color: ink, weight: FontWeight.w800),
    );
    final fare = Text(
      _fare(d),
      style: look.text(AzText.sizeBody, color: ink, weight: FontWeight.w800),
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        storeLabel(
          styling: look.styling,
          category: _kind(d),
          index: index,
          ink: ink,
        ),
        look.aligned ? _titleAndFare(name, fare) : name,
        Text(
          duration == null ? _arrival(d) : '${_arrival(d)} · $duration',
          style: look.text(AzText.sizeBodyS, color: look.quiet),
        ),
        for (final line in details)
          Text(line, style: look.text(AzText.sizeBodyS, color: look.quiet)),
        if (!look.aligned) ...[const SizedBox(height: 3), fare],
        const SizedBox(height: 3),
        _Status(look, d),
      ],
    );
    return _Open(
      view,
      d,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: look.gap),
        child: _largeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(height: 4)],
                  facts,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 14)],
                  Expanded(child: facts),
                  if (d.bookable)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Icon(
                        HugeIconsStroke.arrowUpRight01,
                        color: look.ink,
                        size: 20,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _Time extends StatelessWidget {
  const _Time(this.look, this.departure, {this.size = 30});

  final RideLook look;
  final RideDeparture departure;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    rideClock(departure.departureAt),
    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
    style: TextStyle(
      color: departure.bookable ? look.ink : look.quiet,
      fontSize: size,
      fontWeight: FontWeight.w900,
      letterSpacing: -1,
      height: 1.1,
      fontFeatures: AzText.tabular,
    ),
  );
}

/// The supporting lines the operator can turn off. Times, fares, seats and
/// delays are never among them.
List<String> _extras(RideLook look, RideDeparture d, {bool vehicle = true}) => [
  if (look.design.showDescription) ...[
    if (d.routeName.trim().isNotEmpty) d.routeName.trim(),
    if (vehicle) d.vehicleLabel,
  ],
];

// ── DEPARTURE BOARD ──────────────────────────────────────────────────────────

class _Departures extends StatelessWidget {
  const _Departures(this.view, this.list);

  final RidePresentationBody view;
  final List<RideDeparture> list;

  @override
  Widget build(BuildContext context) {
    final look = view.look;
    final origins = {for (final d in list) d.origin.trim().toLowerCase()};
    final shared = origins.length == 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shared)
          Text(
            'Leaving ${_place(list.first.origin)}',
            style: look.text(
              AzText.sizeBody,
              color: look.quiet,
              weight: FontWeight.w700,
            ),
          ),
        for (final (i, d) in list.indexed) ...[
          if (i > 0) _Rule(look),
          _Line(
            view,
            d,
            index: i,
            leading: _Time(look, d),
            title: shared
                ? _place(d.destination)
                : '${_place(d.origin)} to ${_place(d.destination)}',
            details: _extras(look, d),
          ),
        ],
      ],
    );
  }
}

// ── ROUTE GUIDE ──────────────────────────────────────────────────────────────

class _Route extends StatelessWidget {
  const _Route(this.view, this.list);

  final RidePresentationBody view;
  final List<RideDeparture> list;

  @override
  Widget build(BuildContext context) {
    final look = view.look;
    final routes = <String, RideDeparture>{};
    for (final d in list) {
      routes.putIfAbsent(rideRouteKey(d), () => d);
    }
    // The passenger's choice first, then the operator's, then the soonest.
    final active = routes.containsKey(view.selectedRoute)
        ? view.selectedRoute!
        : rideRouteKey(look.design.ordered(list, (d) => d.id).first);
    final route = routes[active]!;
    final onRoute = [
      for (final d in list)
        if (rideRouteKey(d) == active) d,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (routes.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, entry) in routes.entries.indexed)
                _RouteTab(
                  key: Key('ride-route-$i'),
                  look: look,
                  label:
                      '${_place(entry.value.origin)} to '
                      '${_place(entry.value.destination)}',
                  selected: entry.key == active,
                  onTap: () => view.onRoute(entry.key),
                ),
            ],
          ),
          SizedBox(height: look.gap),
        ],
        Semantics(
          container: true,
          label:
              'Route from ${_place(route.origin)} to '
              '${_place(route.destination)}. '
              'Stops on the way are not shown here.',
          excludeSemantics: true,
          child: Container(
            key: const Key('ride-route-trail'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: look.wash,
              borderRadius: BorderRadius.circular(18),
            ),
            child: CustomPaint(
              painter: _TrailPainter(look.ink),
              child: Padding(
                padding: const EdgeInsets.only(left: 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _place(route.origin),
                      style: look.text(
                        AzText.sizeTitle,
                        weight: FontWeight.w800,
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: look.gap),
                      child: Text(
                        'Stops on the way are not shown here',
                        style: look.text(AzText.sizeBodyS, color: look.quiet),
                      ),
                    ),
                    Text(
                      _place(route.destination),
                      style: look.text(
                        AzText.sizeTitle,
                        weight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        for (final (i, d) in onRoute.indexed) ...[
          if (i > 0) _Rule(look),
          _Line(
            view,
            d,
            index: i,
            leading: _Time(look, d, size: 24),
            title: d.bookable ? 'Choose seats' : 'Cannot be booked',
            details: _extras(look, d),
          ),
        ],
      ],
    );
  }
}

class _RouteTab extends StatelessWidget {
  const _RouteTab({
    super.key,
    required this.look,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final RideLook look;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    void tap() {
      AzamanHaptics.selection();
      onTap();
    }

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      onTap: tap,
      excludeSemantics: true,
      child: Material(
        color: selected ? look.tone : look.wash,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: MediaQuery.highContrastOf(context)
              ? BorderSide(color: look.ink)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Text(
                label,
                style: look.text(
                  AzText.sizeBody,
                  color: selected ? Colors.white : look.ink,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The two ends of the route. The line between them is dotted because the
/// stops along it are not known.
class _TrailPainter extends CustomPainter {
  const _TrailPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const x = 7.0;
    final top = math.min(12.0, size.height / 2);
    final bottom = size.height - top;
    for (var y = top + 11; y < bottom - 8; y += 6) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 1), paint);
    }
    canvas.drawRect(
      Rect.fromCenter(center: Offset(x, bottom), width: 11, height: 11),
      paint,
    );
    canvas.drawCircle(Offset(x, top), 5, paint..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_TrailPainter old) => old.color != color;
}

// ── VEHICLE FIRST ────────────────────────────────────────────────────────────

class _Fleet extends StatelessWidget {
  const _Fleet(this.view, this.list);

  final RidePresentationBody view;
  final List<RideDeparture> list;

  @override
  Widget build(BuildContext context) {
    final look = view.look;
    // The operator's pick leads while it can be booked, then the soonest
    // departure that can. If none can, the first one still shows its coach.
    final ordered = look.design.ordered(list, (d) => d.id);
    final lead = ordered.firstWhere(
      (d) => d.bookable,
      orElse: () => ordered.first,
    );
    final rest = [
      for (final d in list)
        if (d.id != lead.id) d,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Lead(view, lead),
        if (rest.isNotEmpty) ...[
          SizedBox(height: look.gap + 6),
          Text(
            'Other departures',
            style: look.text(AzText.sizeTitle, weight: FontWeight.w800),
          ),
          for (final (i, d) in rest.indexed) ...[
            if (i > 0) _Rule(look),
            _Line(
              view,
              d,
              // The leading vehicle is the first.
              index: i + 1,
              leading: look.noPhoto
                  ? null
                  : _softPhoto(
                      look,
                      d,
                      look.colors.background,
                      RideVehicle(
                        type: d.vehicleType,
                        make: d.vehicleMake,
                        model: d.vehicleModel,
                        photo: d.vehiclePhoto,
                        accent: d.operatorAccent,
                        name: d.operatorName,
                        shortName: d.operatorLiveryName,
                        ink: look.quiet,
                        staticThumbnail: true,
                      ),
                    ),
              title: '${rideClock(d.departureAt)} · ${_place(d.destination)}',
              details: [
                'From ${_place(d.origin)}',
                d.vehicleLabel,
                ..._extras(look, d, vehicle: false),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

/// Soft edges belong to a photo; a drawing has no background to fade.
Widget _softPhoto(
  RideLook look,
  RideDeparture d,
  Color paper,
  Widget picture,
) => _hasPhoto(d)
    ? storePhoto(styling: look.styling, paper: paper, child: picture)
    : picture;

/// The leading vehicle, large, with its departure and the way to its seats.
class _Lead extends StatelessWidget {
  const _Lead(this.view, this.departure);

  final RidePresentationBody view;
  final RideDeparture departure;

  @override
  Widget build(BuildContext context) {
    final look = view.look;
    final d = departure;
    final duration = rideDurationText(d.durationMins);
    final hasPhoto = _hasPhoto(d);
    final styled = look.styling != null;
    final drawing = _VehicleDrawing(
      look,
      d,
      inset: hasPhoto && look.styling?.photo == 'soft',
    );
    final trip = Text(
      '${rideClock(d.departureAt)} · ${_place(d.origin)} to '
      '${_place(d.destination)}',
      style: look.text(AzText.sizeBodyL, weight: FontWeight.w700),
    );
    final fare = Text(
      _fare(d),
      style: look.text(AzText.sizeBodyL, weight: FontWeight.w800),
    );
    final action = d.bookable ? 'Choose seats' : 'Cannot be booked';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.wash,
        borderRadius: BorderRadius.circular(20),
      ),
      child: _Open(
        view,
        d,
        radius: 20,
        child: Column(
          key: const Key('ride-fleet-lead'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!look.noPhoto)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: AspectRatio(
                    aspectRatio: look.ratio,
                    child: _softPhoto(
                      look,
                      d,
                      look.wash,
                      hasPhoto
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: AzamanNetworkImage(
                                imageUrl: d.vehiclePhoto,
                                fit: BoxFit.cover,
                                placeholder: (_, _) => const SizedBox.expand(),
                                errorWidget: (_, _, _) => drawing,
                              ),
                            )
                          : drawing,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: storeLabel(
                      styling: look.styling,
                      category: _kind(d),
                      index: 0,
                      ink: look.ink,
                    ),
                  ),
                  Text(
                    d.vehicleLabel,
                    style: look.text(
                      AzText.sizeTitleL,
                      weight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  look.aligned ? _titleAndFare(trip, fare) : trip,
                  Text(
                    duration == null
                        ? _arrival(d)
                        : '${_arrival(d)} · $duration',
                    style: look.text(AzText.sizeBody, color: look.quiet),
                  ),
                  for (final line in _extras(look, d, vehicle: false))
                    Text(
                      line,
                      style: look.text(AzText.sizeBody, color: look.quiet),
                    ),
                  if (styled && !look.aligned) ...[
                    const SizedBox(height: 6),
                    fare,
                  ],
                  const SizedBox(height: 6),
                  _Status(look, d),
                  SizedBox(height: look.gap),
                  Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: d.bookable ? look.tone : null,
                      border: d.bookable
                          ? null
                          : Border.all(color: look.colors.divider),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      // Styled, the fare has its own place above.
                      styled ? action : '$action · ${_fare(d)}',
                      textAlign: TextAlign.center,
                      style: look.text(
                        AzText.sizeButton,
                        color: d.bookable ? Colors.white : look.quiet,
                        weight: FontWeight.w800,
                      ),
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

/// The catalogue picture when the operator has no photo: the real model when
/// there is one, otherwise the type of vehicle. It says that it is a drawing.
class _VehicleDrawing extends StatelessWidget {
  const _VehicleDrawing(this.look, this.departure, {this.inset = false});

  final RideLook look;
  final RideDeparture departure;

  /// Keeps the words in the clear middle when the edges around it fade.
  final bool inset;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final d = departure;
      final width = math.max(0.0, box.maxWidth - 24);
      final side = inset ? box.maxWidth * 0.2 : 12.0;
      final bottom = inset ? box.maxHeight * 0.16 : 8.0;
      final height = inset
          ? box.maxHeight * 0.4
          : math.max(0.0, box.maxHeight - 40);
      final real = AzVehicleImage.real(
        make: d.vehicleMake,
        model: d.vehicleModel,
        width: width,
        height: height,
        placeholderColor: look.quiet,
      );
      final picture = real.vehicle != null
          ? real
          : AzVehicleImage.generic(
              type: d.vehicleType,
              make: d.vehicleMake,
              model: d.vehicleModel,
              livery: d.operatorAccent,
              width: width,
              height: height,
              placeholderColor: look.quiet,
            );
      return Stack(
        children: [
          Positioned.fill(child: Center(child: picture)),
          Positioned(
            left: side,
            right: side,
            bottom: bottom,
            child: Text(
              picture.vehicle == null
                  ? 'No picture of this vehicle yet'
                  : 'Illustration, not a photo of this vehicle',
              textAlign: TextAlign.center,
              style: look.text(AzText.sizeLabel, color: look.quiet),
            ),
          ),
        ],
      );
    },
  );
}
