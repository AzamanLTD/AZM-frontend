// =============================================================================
// RIDE: FIND A COACH
//
// The page behind /marketplace/transit (every operator) and
// /business-market/:bizId/transit (one operator's departures). It is the
// departure board (see ride_board.dart): the route ticket and the date strip
// on the upper panel, which follows the mode; the departures of the chosen
// day on the lower area, which follows the member's card colour.
//
// Picking a departure opens its seat map. My trips is one tap away in the
// header, because on a travel day that is where the passenger goes first.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

class RideSearchScreen extends ConsumerStatefulWidget {
  /// One operator's departures (its own page), or null for every operator.
  final String? businessProfileId;

  /// The day the board opens on; today when null (tests pin it).
  final DateTime? initialDay;
  final String? initialFrom;
  final String? initialTo;

  const RideSearchScreen({
    super.key,
    this.businessProfileId,
    this.initialDay,
    this.initialFrom,
    this.initialTo,
  });

  @override
  ConsumerState<RideSearchScreen> createState() => _RideSearchScreenState();
}

class _RideSearchScreenState extends ConsumerState<RideSearchScreen> {
  late RideQuery _query;

  @override
  void initState() {
    super.initState();
    final now = widget.initialDay ?? DateTime.now();
    _query = RideQuery(
      from: widget.initialFrom,
      to: widget.initialTo,
      day: DateTime(now.year, now.month, now.day),
      businessProfileId: widget.businessProfileId,
    );
  }

  Future<void> _pick({required bool from}) async {
    final colors = homePanelColors(ref.read(themeProvider));
    final picked = await showRideTownPicker(
      context,
      title: from ? 'Leaving from' : 'Going to',
      colors: colors,
    );
    if (picked == null || !mounted) return;
    final value = picked.isEmpty ? null : picked;
    setState(() {
      _query = RideQuery(
        from: from ? value : _query.from,
        to: from ? _query.to : value,
        day: _query.day,
        businessProfileId: _query.businessProfileId,
      );
    });
  }

  void _open(RideDeparture d) =>
      context.push('/marketplace/transit/${d.id}/seats');

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final upper = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final lowerFill = homeLowerFill(theme.colors.isDark, theme.cardVariant);
    final days = ref.watch(rideDaysProvider(_query)).valueOrNull;
    final strip =
        days ??
        [
          for (var i = 0; i < 14; i++)
            RideDay(
              date: DateTime(
                _query.day.year,
                _query.day.month,
                _query.day.day + i,
              ),
              departures: 0,
              withSeats: 0,
            ),
        ];
    final selectedKey = rideDayKey(_query.day);
    final next = days
        ?.where(
          (d) =>
              d.departures > 0 && rideDayKey(d.date).compareTo(selectedKey) > 0,
        )
        .map((d) => d.date)
        .firstOrNull;

    return Scaffold(
      backgroundColor: lowerFill,
      body: CustomScrollView(
        key: const Key('ride-search'),
        slivers: [
          SliverToBoxAdapter(
            child: HomePanelScope(
              colors: upper,
              child: Container(
                color: upper.background,
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              onPressed: () => Navigator.maybePop(context),
                              icon: Icon(
                                HugeIconsStroke.arrowLeft01,
                                color: upper.textPrimary,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                widget.businessProfileId == null
                                    ? 'Ride'
                                    : 'Departures',
                                style: TextStyle(
                                  color: upper.textPrimary,
                                  fontSize: AzText.sizeTitleXl,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              key: const Key('ride-my-trips'),
                              onPressed: () =>
                                  context.push('/marketplace/transit/my-trips'),
                              icon: Icon(
                                HugeIconsStroke.ticket01,
                                size: 18,
                                color: upper.textPrimary,
                              ),
                              label: Text(
                                'My trips',
                                style: TextStyle(
                                  color: upper.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                        child: RideRouteTicket(
                          query: _query,
                          colors: upper,
                          onPickFrom: () => _pick(from: true),
                          onPickTo: () => _pick(from: false),
                          onSwap: () =>
                              setState(() => _query = _query.swapped()),
                        ),
                      ),
                      RideDateStrip(
                        days: strip,
                        selected: _query.day,
                        colors: upper,
                        onSelect: (d) =>
                            setState(() => _query = _query.copyWith(day: d)),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12, left: 4),
                    child: Text(
                      rideDayLabel(_query.day),
                      style: TextStyle(
                        color: lower.textPrimary,
                        fontSize: AzText.sizeTitle,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  RideDepartureList(
                    query: _query,
                    colors: lower,
                    onOpen: _open,
                    showOperator: widget.businessProfileId == null,
                    nextDayWithDepartures: next,
                    onJumpToDay: (d) =>
                        setState(() => _query = _query.copyWith(day: d)),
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
