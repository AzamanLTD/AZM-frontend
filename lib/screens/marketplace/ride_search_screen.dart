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
import 'parcel_request_screen.dart';
import 'my_parcels_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/experiences/transit/ride_next_panel.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/ride_recent_searches.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/az_message.dart';

class RideSearchScreen extends ConsumerStatefulWidget {
  /// One operator's departures (its own page), or null for every operator.
  final String? businessProfileId;

  /// The day the board opens on; today when null (tests pin it).
  final bool embedded;
  final DateTime? initialDay;
  final bool initialParcel;
  final String? initialFrom;
  final String? initialTo;

  const RideSearchScreen({
    super.key,
    this.businessProfileId,
    this.initialDay,
    this.embedded = false,
    this.initialParcel = false,
    this.initialFrom,
    this.initialTo,
  });

  @override
  ConsumerState<RideSearchScreen> createState() => _RideSearchScreenState();
}

class _RideSearchScreenState extends ConsumerState<RideSearchScreen> {
  late RideQuery _query;
  late bool _parcel = widget.initialParcel;

  /// The one operator the "every operator" board is narrowed to, or null for
  /// any operator (the default). Only ever set on the every-operator board;
  /// an operator's own page is already a single operator.
  String? _operatorFilter;

  /// The route and operator the passenger asked the next departure for, or
  /// null. Changing either one drops the question with its answer.
  RideQuery? _next;

  @override
  void initState() {
    super.initState();
    final now = widget.initialDay ?? rideToday(DateTime.now());
    _query = RideQuery(
      from: widget.initialFrom,
      to: widget.initialTo,
      day: DateTime(now.year, now.month, now.day),
      businessProfileId: widget.businessProfileId,
    );
  }

  /// The query the board actually asks for: [_query], narrowed to the chosen
  /// operator when one is picked on the every-operator board. The from / to /
  /// day selection is carried through unchanged.
  RideQuery get _effectiveQuery {
    final op = _operatorFilter;
    if (op == null || widget.businessProfileId != null) return _query;
    return RideQuery(
      from: _query.from,
      to: _query.to,
      day: _query.day,
      businessProfileId: op,
    );
  }

  void _setOperator(String? id) {
    if (_operatorFilter == id) return;
    setState(() {
      _operatorFilter = id;
      _next = null;
    });
  }

  void _applyRecent(RideRecentSearch recent) {
    setState(() {
      _next = null;
      _query = RideQuery(
        from: recent.from,
        to: recent.to,
        day: _query.day,
        businessProfileId: _query.businessProfileId,
      );
    });
  }

  Future<void> _pick({required bool from}) async {
    final colors = homePanelColors(ref.read(themeProvider));
    final picked = await showRideTownPicker(
      context,
      title: from ? 'Leaving from' : 'Going to',
      colors: colors,
      onRoute: (origin, destination) {
        if (!mounted) return;
        setState(() {
          _next = null;
          _query = _query.copyWith(from: origin, to: destination);
        });
      },
      onNext: (origin, destination) {
        if (!mounted) return;
        setState(() {
          _query = _query.copyWith(from: origin, to: destination);
          _next = _effectiveQuery;
        });
        // Asking again for the same route asks the server again.
        ref.invalidate(rideNextProvider(_next!));
      },
    );
    if (picked == null || !mounted) return;
    final value = picked.isEmpty ? null : picked;
    setState(() {
      _next = null;
      _query = RideQuery(
        from: from ? value : _query.from,
        to: from ? _query.to : value,
        day: _query.day,
        businessProfileId: _query.businessProfileId,
      );
    });
  }

  void _remember() {
    // Opening a departure is the intentional search worth remembering (not the
    // towns tapped while browsing). The record is a no-op when nobody is
    // signed in or when neither end is set.
    ref
        .read(rideRecentSearchesProvider.notifier)
        .record(RideRecentSearch(from: _query.from, to: _query.to));
  }

  void _open(RideDeparture d) {
    _remember();
    context.push('/marketplace/transit/${d.id}/seats');
  }

  /// The read-only departure page, which reads the trip afresh. It may have
  /// moved or filled up meanwhile, so the answer is asked for again on return.
  Future<void> _viewNext(RideDeparture d) async {
    final asked = _next;
    _remember();
    await context.push('/ride/${d.id}');
    if (!mounted || asked == null || _next != asked) return;
    ref.invalidate(rideNextProvider(asked));
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final upper = widget.embedded
        ? homeLowerColors(theme)
        : homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final lowerFill = homeLowerFill(theme.colors.isDark, theme.cardVariant);
    final effective = _effectiveQuery;
    final departures = ref.watch(rideDeparturesProvider(effective)).valueOrNull;
    final showParcelMode =
        _parcel ||
        (departures?.any((d) => canRequestParcel(d, DateTime.now())) ?? false);
    final days = ref.watch(rideDaysProvider(effective)).valueOrNull;

    // Recent roads are offered only on the every-operator board, and only once
    // somebody is signed in (the provider keeps them per account).
    final recents = widget.businessProfileId == null
        ? ref.watch(rideRecentSearchesProvider)
        : const <RideRecentSearch>[];

    // The operator choices are the operators already on today's board, read
    // from the unnarrowed day so the picker keeps every operator even while
    // one is selected. No extra request when nothing is narrowed: it is the
    // same provider the list already watches.
    final operators = widget.businessProfileId == null
        ? rideOperatorsOf(
            ref.watch(rideDeparturesProvider(_query)).valueOrNull ?? const [],
          )
        : const <RideOperator>[];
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

    final board = CustomScrollView(
      key: const Key('ride-search'),
      slivers: [
        SliverToBoxAdapter(
          child: HomePanelScope(
            colors: upper,
            child: Container(
              color: widget.embedded ? null : upper.background,
              child: SafeArea(
                top: !widget.embedded,
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!widget.embedded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              onPressed: () {
                                if (Navigator.canPop(context)) {
                                  Navigator.maybePop(context);
                                } else {
                                  context.go(AzRoutes.shell);
                                }
                              },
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
                        onSwap: () => setState(() {
                          _next = null;
                          _query = _query.swapped();
                        }),
                      ),
                    ),
                    if (recents.isNotEmpty)
                      _RideRecentRow(
                        recents: recents,
                        colors: upper,
                        onPick: _applyRecent,
                        onClear: () async {
                          final cleared = await ref
                              .read(rideRecentSearchesProvider.notifier)
                              .clear();
                          if (!cleared && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              azMessage(
                                'Could not clear your routes. Try again.',
                              ),
                            );
                          }
                        },
                      ),
                    RideDateStrip(
                      days: strip,
                      selected: _query.day,
                      colors: upper,
                      onSelect: (d) =>
                          setState(() => _query = _query.copyWith(day: d)),
                    ),
                    if (operators.length > 1 || _operatorFilter != null)
                      _RideOperatorRow(
                        operators: operators,
                        selected: _operatorFilter,
                        colors: upper,
                        onSelect: _setOperator,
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
                if (showParcelMode)
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final mode in [false, true])
                        ChoiceChip(
                          key: ValueKey(
                            mode ? 'ride-parcel-mode' : 'ride-seat-mode',
                          ),
                          label: Text(mode ? 'Send a parcel' : 'Seats'),
                          avatar: Icon(
                            mode
                                ? HugeIconsStroke.package
                                : HugeIconsStroke.ticket01,
                            size: 18,
                            color: _parcel == mode
                                ? lower.background
                                : lower.textPrimary,
                          ),
                          labelStyle: TextStyle(
                            color: _parcel == mode
                                ? lower.background
                                : lower.textPrimary,
                          ),
                          selectedColor: lower.textPrimary,
                          backgroundColor: lower.card,
                          selected: _parcel == mode,
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            _parcel = mode;
                            _next = null;
                          }),
                        ),
                      if (_parcel)
                        TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const MyParcelsScreen(),
                            ),
                          ),
                          child: Text(
                            'My parcels',
                            style: TextStyle(color: lower.textPrimary),
                          ),
                        ),
                    ],
                  ),
                if (_parcel)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Choose a departure. The operator checks the parcel and confirms the fare at the station.',
                      style: TextStyle(color: lower.textPrimary),
                    ),
                  ),
                if (_parcel ? null : _next case final next?)
                  RideNextPanel(
                    key: ValueKey(next),
                    query: next,
                    colors: lower,
                    onView: _viewNext,
                    onClose: () => setState(() => _next = null),
                  ),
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
                  query: effective,
                  colors: lower,
                  onOpen: _open,
                  listBuilder: !_parcel
                      ? null
                      : (departures) {
                          final available = departures
                              .where((d) => canRequestParcel(d, DateTime.now()))
                              .toList();
                          if (available.isEmpty) {
                            return Text(
                              'No parcel departures on this date. Try another day.',
                              style: TextStyle(color: lower.textPrimary),
                            );
                          }
                          return Column(
                            children: [
                              for (final d in available)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Material(
                                    color: lower.card,
                                    borderRadius: BorderRadius.circular(24),
                                    clipBehavior: Clip.antiAlias,
                                    child: ListTile(
                                      key: ValueKey('parcel-trip-${d.id}'),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 10,
                                          ),
                                      title: Text(
                                        '${d.origin} → ${d.destination}',
                                        style: TextStyle(
                                          color: lower.textPrimary,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      subtitle: Text(
                                        '${d.operatorName ?? '—'} · ${rideClock(d.departureAt)}',
                                        style: TextStyle(
                                          color: lower.textPrimary,
                                        ),
                                      ),
                                      trailing: Icon(
                                        HugeIconsStroke.package,
                                        color: lower.textPrimary,
                                      ),
                                      onTap: () {
                                        _remember();
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                ParcelRequestScreen(trip: d),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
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
    );
    if (widget.embedded) return board;
    return Scaffold(backgroundColor: lowerFill, body: board);
  }
}

// ── RECENT ROADS (upper panel) ───────────────────────────────────────────────

/// "Accra → Kumasi" for a remembered road; "Any" stands in for an open end.
String _recentLabel(RideRecentSearch r) {
  final from = (r.from == null || r.from!.isEmpty) ? 'Any' : r.from!;
  final to = (r.to == null || r.to!.isEmpty) ? 'Any' : r.to!;
  return '$from → $to';
}

/// A one-tap strip of the roads this account last searched, with a clear
/// action. Each chip restores that from / to selection.
class _RideRecentRow extends StatelessWidget {
  final List<RideRecentSearch> recents;
  final AzamanColors colors;
  final ValueChanged<RideRecentSearch> onPick;
  final VoidCallback onClear;

  const _RideRecentRow({
    required this.recents,
    required this.colors,
    required this.onPick,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final hc = MediaQuery.highContrastOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent',
                    style: TextStyle(
                      color: hc ? colors.textPrimary : colors.textTertiary,
                      fontSize: AzText.sizeLabel,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                InkWell(
                  key: const Key('ride-recents-clear'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: onClear,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Semantics(
                      button: true,
                      label: 'Clear recent searches',
                      excludeSemantics: true,
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: AzText.sizeLabel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView.separated(
              key: const Key('ride-recents'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: recents.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => _RideChip(
                chipKey: Key('ride-recent-$i'),
                label: _recentLabel(recents[i]),
                colors: colors,
                icon: HugeIconsStroke.time04,
                onTap: () => onPick(recents[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── OPERATOR FILTER (upper panel) ────────────────────────────────────────────

/// A chip strip that narrows the every-operator board to one coach company;
/// "All" (the default) keeps every operator.
class _RideOperatorRow extends StatelessWidget {
  final List<RideOperator> operators;
  final String? selected;
  final AzamanColors colors;
  final ValueChanged<String?> onSelect;

  const _RideOperatorRow({
    required this.operators,
    required this.selected,
    required this.colors,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SizedBox(
        height: 48,
        child: ListView.separated(
          key: const Key('ride-operator-filter'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: operators.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            if (i == 0) {
              return _RideChip(
                chipKey: const Key('ride-operator-all'),
                label: 'All operators',
                colors: colors,
                selected: selected == null,
                onTap: () => onSelect(null),
              );
            }
            final op = operators[i - 1];
            return _RideChip(
              chipKey: Key('ride-operator-${op.id}'),
              label: op.name,
              colors: colors,
              selected: selected == op.id,
              onTap: () => onSelect(op.id),
            );
          },
        ),
      ),
    );
  }
}

// ── A CHIP ───────────────────────────────────────────────────────────────────

/// A squircle pill used by the recent-roads and operator strips: filled in the
/// panel ink when selected, outlined otherwise. High contrast firms the edge.
class _RideChip extends StatelessWidget {
  final String label;
  final AzamanColors colors;
  final VoidCallback onTap;
  final bool selected;
  final IconData? icon;
  final Key? chipKey;

  const _RideChip({
    required this.label,
    required this.colors,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.chipKey,
  });

  @override
  Widget build(BuildContext context) {
    final hc = MediaQuery.highContrastOf(context);
    final fg = selected ? colors.background : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        key: chipKey,
        color: selected ? colors.textPrimary : colors.surface,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            color: selected
                ? colors.textPrimary
                : (hc ? colors.textPrimary : colors.divider),
            width: hc ? 1.2 : 0.8,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: fg),
                  const SizedBox(width: 6),
                ],
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: AzText.sizeBodyS,
                      fontWeight: FontWeight.w700,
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
}
