// lib/work/ride/work_ride_tab.dart
// =============================================================================
// TRIP HUB (Work mode, Ride): My trip, Sell seats, Counter, Vehicle. Approved
// mock: 04-ride.png, screens 1 to 4.
//
// Benchmarks: Uber and Bolt driver "next trip" card with one primary action,
// RedBus and Busbud seat maps (free, held, sold, yours), Bolt Fleet vehicle
// list with status pills, Square POS end-of-day tender breakdown.
//
// Against the real server this tab is RideLiveSection (ride_live_section.dart),
// which uses only the routes the backend has. The views in THIS file follow the
// PROPOSED contract in ride_data.dart (staff MoMo, closing a counter, assigning
// a vehicle), which only the demo answers, so they show in demo mode alone.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/ride/ride_data.dart';
import 'package:azaman/work/ride/ride_live_section.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_choice.dart';

enum RideView { trip, seats, counter, vehicle }

RideLiveView rideStationFor(RideView v) => switch (v) {
  RideView.trip => RideLiveView.trip,
  RideView.seats => RideLiveView.seats,
  RideView.counter => RideLiveView.summary,
  RideView.vehicle => RideLiveView.vehicle,
};

/// The views this worker's rights open. On the real server each one asks for
/// the right its own route checks (see [rideLiveViewsFor]).
List<RideView> rideViewsFor(StaffAccess a, {bool? demo}) {
  if (demo ?? AppConfig.demoMode) {
    return [
      if (a.canRunTrips) ...[RideView.trip, RideView.seats, RideView.counter],
      if (a.canAssignVehicles) RideView.vehicle,
    ];
  }
  return [
    for (final v in rideLiveViewsFor(a))
      switch (v) {
        RideLiveView.trip => RideView.trip,
        RideLiveView.seats => RideView.seats,
        RideLiveView.summary => RideView.counter,
        RideLiveView.vehicle => RideView.vehicle,
      },
  ];
}

final _phoneRe = RegExp(r'^0\d{9}$');

class WorkRideSection extends StatelessWidget {
  const WorkRideSection({
    super.key,
    required this.access,
    required this.tone,
    this.poll = const Duration(seconds: 2),
    this.demo,
  });
  final StaffAccess access;
  final WorkTone tone;
  final Duration poll;

  /// Which contract to show; the app's demo mode decides unless a test does.
  final bool? demo;

  @override
  Widget build(BuildContext context) => (demo ?? AppConfig.demoMode)
      ? _DemoRideSection(access: access, tone: tone, poll: poll)
      : RideLiveSection(access: access, tone: tone);
}

class _DemoRideSection extends ConsumerStatefulWidget {
  const _DemoRideSection({
    required this.access,
    required this.tone,
    required this.poll,
  });
  final StaffAccess access;
  final WorkTone tone;
  final Duration poll;

  @override
  ConsumerState<_DemoRideSection> createState() => _DemoRideSectionState();
}

class _DemoRideSectionState extends ConsumerState<_DemoRideSection> {
  void _select(RideView v) =>
      ref.read(rideStationProvider(widget.access.business.id).notifier).state =
          rideStationFor(v);

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final views = rideViewsFor(widget.access, demo: true);
    if (views.isEmpty) return const SizedBox.shrink();
    final selected = ref.watch(rideStationProvider(widget.access.business.id));
    final view = views.firstWhere(
      (v) => rideStationFor(v) == selected,
      orElse: () => views.first,
    );
    final trip = ref.watch(rideTripProvider);

    Widget seg(RideView v, String label) => Expanded(
      child: AzChoice(
        selected: view == v,
        child: GestureDetector(
          key: ValueKey('ride-view-${v.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _select(v),
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: view == v ? widget.tone.seed : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: view == v ? Colors.white : colors.textSecondary,
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
          ),
        ),
      ),
    );

    String name(RideView v) => switch (v) {
      RideView.trip => 'Trip',
      RideView.seats => 'Seats',
      RideView.counter => 'Counter',
      RideView.vehicle => 'Vehicle',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (views.length > 1)
          Container(
            padding: const EdgeInsets.all(4),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Row(children: [for (final v in views) seg(v, name(v))]),
          ),
        trip.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Column(
            children: [
              WorkNote(
                key: const ValueKey('ride-problem'),
                kind: WorkNoteKind.warning,
                icon: HugeIconsStroke.alert02,
                text: rideErrorText(e, fallback: 'The trip did not load.'),
              ),
              const SizedBox(height: 12),
              WorkButton(
                label: 'Try again',
                kind: WorkButtonKind.quiet,
                onTap: () => ref.invalidate(rideTripProvider),
              ),
            ],
          ),
          data: (t) => switch (view) {
            RideView.trip => _TripView(
              trip: t,
              tone: widget.tone,
              canVehicle: widget.access.canAssignVehicles,
              onGo: (v) => _select(v),
            ),
            RideView.seats => _SeatsView(
              trip: t,
              tone: widget.tone,
              poll: widget.poll,
            ),
            RideView.counter => _CounterView(trip: t, tone: widget.tone),
            RideView.vehicle => _VehicleView(trip: t, tone: widget.tone),
          },
        ),
      ],
    );
  }
}

// ── shared bits ─────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  const _Card({required this.colors, required this.child, this.pad = 16});
  final dynamic colors;
  final Widget child;
  final double pad;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(pad),
    margin: const EdgeInsets.only(bottom: 12),
    decoration: ShapeDecoration(
      color: colors.surface as Color,
      shape: ContinuousRectangleBorder(
        borderRadius: BorderRadius.circular(40),
        side: BorderSide(color: colors.border as Color),
      ),
    ),
    child: child,
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.keyName,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.colors,
    this.primary = false,
    this.tone,
  });
  final String keyName, label;
  final IconData icon;
  final VoidCallback onTap;
  final dynamic colors;
  final bool primary;
  final WorkTone? tone;
  @override
  Widget build(BuildContext context) {
    final bg = primary
        ? (tone?.seed ?? kWorkSealBlue)
        : colors.surface as Color;
    final fg = primary ? Colors.white : colors.textPrimary as Color;
    return Expanded(
      child: GestureDetector(
        key: ValueKey(keyName),
        onTap: onTap,
        child: Container(
          height: 84,
          decoration: ShapeDecoration(
            color: bg,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(36),
              side: primary
                  ? BorderSide.none
                  : BorderSide(color: colors.border as Color),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: fg, size: 24),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _time(DateTime? t) => t == null
    ? '—'
    : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

Widget _busy() => const Padding(
  padding: EdgeInsets.all(32),
  child: Center(child: CircularProgressIndicator()),
);

// ── 1. My trip ──────────────────────────────────────────────────────────────

class _TripView extends ConsumerWidget {
  const _TripView({
    required this.trip,
    required this.tone,
    required this.canVehicle,
    required this.onGo,
  });
  final RideTrip trip;
  final WorkTone tone;
  final bool canVehicle;
  final void Function(RideView) onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final sold = trip.sold;
    final total = trip.total;
    final frac = (sold == null || total == null || total <= 0)
        ? null
        : (sold / total).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Card(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Next trip · ${trip.status.toLowerCase()}',
                style: TextStyle(color: tone.seed, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                '${trip.route} · ${_time(trip.departureAt)}',
                key: const ValueKey('ride-trip-title'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(
                    colors,
                    HugeIconsStroke.bus01,
                    '${trip.vehicleName ?? '—'}${trip.plate == null ? '' : ' · ${trip.plate}'}',
                  ),
                  _chip(
                    colors,
                    HugeIconsStroke.user,
                    'Driver ${trip.driver ?? '—'}',
                  ),
                ],
              ),
            ],
          ),
        ),
        _Card(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Seats',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Sold online ${trip.soldOnline ?? '—'} · Counter ${trip.soldCounter ?? '—'} · Free ${trip.free ?? '—'}',
                          key: const ValueKey('ride-seat-line'),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${sold ?? '—'}/${total ?? '—'}',
                    key: const ValueKey('ride-seat-count'),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 26,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (frac != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: frac,
                    minHeight: 8,
                    color: tone.seed,
                    backgroundColor: colors.border,
                  ),
                ),
            ],
          ),
        ),
        Row(
          children: [
            _Tile(
              keyName: 'ride-board',
              icon: HugeIconsStroke.qrCode,
              label: 'Board by scan',
              primary: true,
              tone: tone,
              colors: colors,
              onTap: () => context.push('/marketplace/business/trips'),
            ),
            const SizedBox(width: 12),
            _Tile(
              keyName: 'ride-sell',
              icon: HugeIconsStroke.ticket01,
              label: 'Sell a seat',
              colors: colors,
              onTap: () => onGo(RideView.seats),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _Tile(
              keyName: 'ride-vehicle',
              icon: HugeIconsStroke.bus01,
              label: 'Vehicle',
              colors: colors,
              onTap: () => canVehicle
                  ? onGo(RideView.vehicle)
                  : ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Assigning a vehicle needs the dispatcher right.',
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            _Tile(
              keyName: 'ride-passengers',
              icon: HugeIconsStroke.userGroup,
              label: 'Passengers',
              colors: colors,
              onTap: () => context.push('/marketplace/business/trips'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Icon(
                HugeIconsStroke.checkmarkCircle02,
                color: tone.seed,
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Boarded ${trip.boarded ?? '—'} of ${sold ?? '—'} sold',
                key: const ValueKey('ride-boarded'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chip(dynamic colors, IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: tone.seed.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: tone.seed),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              color: colors.textPrimary as Color,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ),
      ],
    ),
  );
}

// ── 3. Sell seats ───────────────────────────────────────────────────────────

class _SeatsView extends ConsumerStatefulWidget {
  const _SeatsView({
    required this.trip,
    required this.tone,
    required this.poll,
  });
  final RideTrip trip;
  final WorkTone tone;
  final Duration poll;

  @override
  ConsumerState<_SeatsView> createState() => _SeatsViewState();
}

class _SeatsViewState extends ConsumerState<_SeatsView> {
  final _picked = <String>[];
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String? _key;
  bool _working = false;
  String? _problem;
  CounterSale? _sale;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(seatMapProvider(widget.trip.id));
    ref.invalidate(rideTripProvider);
    ref.invalidate(counterSummaryProvider(widget.trip.id));
  }

  bool get _hasWho =>
      _name.text.trim().length >= 2 || _phoneRe.hasMatch(_phone.text.trim());

  Future<void> _sell(String method) async {
    if (_working || _picked.isEmpty) return;
    setState(() {
      _working = true;
      _problem = null;
    });
    // One key per basket of seats: a second tap repeats the same sale, never
    // a second one.
    _key ??= 'rs-${DateTime.now().microsecondsSinceEpoch}-${_picked.join()}';
    try {
      final s = await ref
          .read(rideServiceProvider)
          .sell(
            widget.trip.id,
            seats: List.of(_picked),
            name: _name.text.trim(),
            phone: _phone.text.trim(),
            method: method,
            key: '$_key-$method',
          );
      if (!mounted) return;
      setState(() {
        _sale = s;
        _working = false;
      });
      _refresh();
      if (s.waiting) _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _problem = rideErrorText(e, fallback: 'The seat was not sold.');
      });
      _refresh();
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.poll, (_) async {
      final s = _sale;
      if (s == null) return;
      try {
        final n = await ref.read(rideServiceProvider).sale(s.id);
        if (!mounted) return;
        setState(() => _sale = n);
        if (!n.waiting) {
          _timer?.cancel();
          _refresh();
        }
      } catch (_) {}
    });
  }

  Future<void> _cancel() async {
    final s = _sale;
    if (s == null) return;
    try {
      await ref.read(rideServiceProvider).cancel(s.id);
      _timer?.cancel();
      if (!mounted) return;
      setState(() {
        _sale = null;
        _picked.clear();
        _key = null;
      });
      _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _problem = rideErrorText(e));
    }
  }

  void _again() {
    _timer?.cancel();
    setState(() {
      _sale = null;
      _picked.clear();
      _key = null;
      _name.clear();
      _phone.clear();
      _problem = null;
    });
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final map = ref.watch(seatMapProvider(widget.trip.id));
    final tone = widget.tone;
    final sale = _sale;

    if (sale != null && !sale.waiting) {
      final paid = sale.paid;
      return Column(
        children: [
          WorkNote(
            key: ValueKey(paid ? 'sale-paid' : 'sale-cancelled'),
            kind: paid ? WorkNoteKind.confirmed : WorkNoteKind.warning,
            icon: paid
                ? HugeIconsStroke.checkmarkCircle02
                : HugeIconsStroke.alert02,
            text: paid
                ? 'Sold. Confirmed by the server. Seat ${sale.seats.join(', ')} · ${ghsOrDash(sale.amount)} by ${sale.method == 'CASH' ? 'cash' : 'MoMo'}.'
                : 'The passenger did not pay. The seats are free again.',
          ),
          if (paid && sale.method == 'CASH') ...[
            const SizedBox(height: 8),
            const WorkNote(
              kind: WorkNoteKind.info,
              icon: HugeIconsStroke.wallet01,
              text: 'Cash is yours to hand in. Azaman never holds it.',
            ),
          ],
          const SizedBox(height: 14),
          WorkButton(
            key: const ValueKey('sale-new'),
            label: 'Sell another seat',
            tone: tone,
            onTap: _again,
          ),
        ],
      );
    }

    final fare = widget.trip.fare ?? map.valueOrNull?.fare;
    final total = fare == null ? null : fare * _picked.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sell seats',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          '${widget.trip.route} · ${_time(widget.trip.departureAt)} · ${ghsOrDash(fare)} a seat',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 12),
        map.when(
          loading: _busy,
          error: (e, _) => WorkNote(
            key: const ValueKey('seats-problem'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: rideErrorText(e, fallback: 'The seats did not load.'),
          ),
          data: (m) => _grid(m, colors, tone),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            _legend(colors, 'Free', null),
            _legend(colors, 'Yours', tone.seed),
            _legend(colors, 'Held', const Color(0xFFFFE9B8)),
            _legend(
              colors,
              'Sold',
              colors.textSecondary.withValues(alpha: 0.18),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (sale != null && sale.waiting) ...[
          WorkNote(
            key: const ValueKey('sale-waiting'),
            kind: WorkNoteKind.pending,
            icon: HugeIconsStroke.clock01,
            text:
                'Waiting for the passenger to approve ${ghsOrDash(sale.amount)}. Not sold yet.',
          ),
          const SizedBox(height: 10),
          WorkButton(
            key: const ValueKey('sale-cancel'),
            label: 'Cancel this sale',
            kind: WorkButtonKind.dangerOutline,
            onTap: _cancel,
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _picked.isEmpty
                          ? 'Pick a seat'
                          : 'Seats ${_picked.join(', ')}',
                      key: const ValueKey('sale-seats'),
                      style: TextStyle(color: colors.textSecondary),
                    ),
                    Text(
                      _picked.isEmpty ? '—' : ghsOrDash(total),
                      key: const ValueKey('sale-total'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _field(colors, 'sale-name', _name, 'Passenger name'),
                const SizedBox(height: 8),
                _field(
                  colors,
                  'sale-phone',
                  _phone,
                  'Phone (0XXXXXXXXX)',
                  number: true,
                ),
                if (_picked.isNotEmpty && !_hasWho)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Name or phone, needed',
                      key: const ValueKey('sale-needs-who'),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 10),
            WorkNote(
              key: const ValueKey('sale-problem'),
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.alert02,
              text: _problem!,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: WorkButton(
                  key: const ValueKey('sale-cash'),
                  label: _working ? 'Selling…' : 'Cash',
                  kind: WorkButtonKind.quiet,
                  icon: HugeIconsStroke.money01,
                  onTap: (_working || _picked.isEmpty || !_hasWho)
                      ? null
                      : () => _sell('CASH'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: WorkButton(
                  key: const ValueKey('sale-momo'),
                  label: 'MoMo',
                  tone: tone,
                  icon: HugeIconsStroke.smartPhone01,
                  onTap:
                      (_working ||
                          _picked.isEmpty ||
                          !_phoneRe.hasMatch(_phone.text.trim()))
                      ? null
                      : () => _sell('MOMO'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _field(
    dynamic colors,
    String k,
    TextEditingController c,
    String hint, {
    bool number = false,
  }) {
    return TextField(
      key: ValueKey(k),
      controller: c,
      keyboardType: number ? TextInputType.phone : TextInputType.name,
      onChanged: (_) => setState(() => _key = null),
      style: TextStyle(color: colors.textPrimary as Color),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: colors.background as Color,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.border as Color),
        ),
      ),
    );
  }

  Widget _legend(dynamic colors, String t, Color? c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: c,
      borderRadius: BorderRadius.circular(14),
      border: c == null ? Border.all(color: colors.border as Color) : null,
    ),
    child: Text(
      t,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: t == 'Yours'
            ? Colors.white
            : t == 'Held'
            ? const Color(0xFF8A5A00)
            : colors.textSecondary as Color,
      ),
    ),
  );

  Widget _grid(SeatMap m, dynamic colors, WorkTone tone) {
    final byId = {for (final s in m.seats) s.id: s};
    final rows = <int>{
      for (final s in m.seats)
        int.tryParse(s.id.replaceAll(RegExp(r'[A-Z]'), '')) ?? 0,
    }.toList()..sort();
    Widget cell(String id) {
      final s = byId[id];
      if (s == null) return const SizedBox(width: 52, height: 48);
      final mine = _picked.contains(id);
      final free = s.status == 'FREE';
      final held = s.status == 'HELD';
      final bg = mine
          ? tone.seed
          : held
          ? const Color(0xFFFFE9B8)
          : free
          ? colors.surface as Color
          : (colors.textSecondary as Color).withValues(alpha: 0.1);
      final fg = mine
          ? Colors.white
          : held
          ? const Color(0xFF8A5A00)
          : free
          ? colors.textPrimary as Color
          : (colors.textSecondary as Color).withValues(alpha: 0.4);
      return AzChoice(
        selected: mine,
        value: held
            ? 'Held'
            : free
            ? 'Free'
            : 'Taken',
        child: GestureDetector(
          key: ValueKey('seat-$id'),
          onTap: free
              ? () => setState(() {
                  mine ? _picked.remove(id) : _picked.add(id);
                  _picked.sort();
                  _key = null;
                })
              : null,
          child: Container(
            width: 52,
            height: 48,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: bg,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: free && !mine
                    ? BorderSide(color: colors.border as Color)
                    : BorderSide.none,
              ),
            ),
            child: Text(
              id,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                cell('${r}A'),
                cell('${r}B'),
                const SizedBox(width: 12),
                cell('${r}C'),
                cell('${r}D'),
              ],
            ),
          ),
      ],
    );
  }
}

// ── 4. Counter sales today ──────────────────────────────────────────────────

class _CounterView extends ConsumerStatefulWidget {
  const _CounterView({required this.trip, required this.tone});
  final RideTrip trip;
  final WorkTone tone;
  @override
  ConsumerState<_CounterView> createState() => _CounterViewState();
}

class _CounterViewState extends ConsumerState<_CounterView> {
  bool _working = false;
  String? _problem;

  Future<void> _close() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Close the counter?'),
        content: const Text(
          'No more seats can be sold at the counter for this trip. This cannot be undone.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('close-no'),
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep open'),
          ),
          TextButton(
            key: const ValueKey('close-yes'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Close counter'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _working = true;
      _problem = null;
    });
    try {
      await ref.read(rideServiceProvider).closeCounter(widget.trip.id);
      ref.invalidate(counterSummaryProvider(widget.trip.id));
      ref.invalidate(rideTripProvider);
    } catch (e) {
      _problem = rideErrorText(e);
    }
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final s = ref.watch(counterSummaryProvider(widget.trip.id));
    final tone = widget.tone;
    return s.when(
      loading: _busy,
      error: (e, _) => WorkNote(
        key: const ValueKey('counter-problem'),
        kind: WorkNoteKind.warning,
        icon: HugeIconsStroke.alert02,
        text: rideErrorText(e, fallback: 'The counter did not load.'),
      ),
      data: (d) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Counter sales today',
            style: TextStyle(color: tone.seed, fontWeight: FontWeight.w700),
          ),
          Text(
            ghsOrDash(d.total),
            key: const ValueKey('counter-total'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 34,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            '${d.tickets ?? '—'} tickets · ${d.trips ?? '—'} trips',
            style: TextStyle(color: colors.textSecondary),
          ),
          const SizedBox(height: 12),
          _Card(
            colors: colors,
            child: Column(
              children: [
                _row(
                  colors,
                  'MoMo (settled to the company)',
                  ghsOrDash(d.momo),
                  'counter-momo',
                ),
                const Divider(height: 20),
                _row(
                  colors,
                  'Cash (yours to hand in)',
                  ghsOrDash(d.cash),
                  'counter-cash',
                ),
                const Divider(height: 20),
                _row(
                  colors,
                  'Unknown amounts',
                  d.unknownTickets == null
                      ? '—'
                      : '${d.unknownTickets} ticket${d.unknownTickets == 1 ? '' : 's'}',
                  'counter-unknown',
                ),
              ],
            ),
          ),
          Text(
            'Cash is recorded and reported; Azaman never holds it. A ticket without a price is counted as unknown, never as GH₵ 0.',
            style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          Text(
            'RECENT',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          _Card(
            colors: colors,
            pad: 8,
            child: Column(
              children: [
                for (final r in d.recent)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          HugeIconsStroke.ticket01,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${r.dest} · ${r.seat}',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          ghsOrDash(r.amount),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          r.method == 'CASH' ? 'Cash' : 'MoMo',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: WorkNote(
                key: const ValueKey('close-problem'),
                kind: WorkNoteKind.warning,
                icon: HugeIconsStroke.alert02,
                text: _problem!,
              ),
            ),
          if (d.closed)
            const WorkNote(
              key: ValueKey('counter-closed'),
              kind: WorkNoteKind.confirmed,
              icon: HugeIconsStroke.checkmarkCircle02,
              text: 'Counter closed for this trip. Confirmed by the server.',
            )
          else
            WorkButton(
              key: const ValueKey('counter-close'),
              label: _working ? 'Closing…' : 'Close counter for this trip',
              tone: tone,
              onTap: _working ? null : _close,
            ),
        ],
      ),
    );
  }

  Widget _row(dynamic colors, String l, String v, String k) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(l, style: TextStyle(color: colors.textSecondary as Color)),
      ),
      Text(
        v,
        key: ValueKey(k),
        style: TextStyle(
          color: colors.textPrimary as Color,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

// ── 2. Assign vehicle ───────────────────────────────────────────────────────

class _VehicleView extends ConsumerStatefulWidget {
  const _VehicleView({required this.trip, required this.tone});
  final RideTrip trip;
  final WorkTone tone;
  @override
  ConsumerState<_VehicleView> createState() => _VehicleViewState();
}

class _VehicleViewState extends ConsumerState<_VehicleView> {
  String? _pick;
  bool _working = false;
  String? _problem;
  String? _done;

  Future<void> _assign(RideVehicle v) async {
    setState(() {
      _working = true;
      _problem = null;
      _done = null;
    });
    try {
      final moved = await ref
          .read(rideServiceProvider)
          .assign(widget.trip.id, v.id);
      ref.invalidate(rideVehiclesProvider);
      ref.invalidate(rideTripProvider);
      ref.invalidate(seatMapProvider(widget.trip.id));
      _done =
          '${v.name} is assigned. Confirmed by the server. ${moved == null ? 'Seat holds moved: —' : '$moved seat holds moved'}.';
      _pick = null;
    } catch (e) {
      _problem = rideErrorText(e, fallback: 'The vehicle was not changed.');
    }
    if (mounted) setState(() => _working = false);
  }

  ({String text, Color bg, Color fg}) _pill(String s) => switch (s) {
    'ASSIGNED' => (
      text: 'Assigned',
      bg: const Color(0xFFE5F5EC),
      fg: const Color(0xFF1A7A48),
    ),
    'FREE' => (
      text: 'Free',
      bg: const Color(0xFFE5F5EC),
      fg: const Color(0xFF1A7A48),
    ),
    'SERVICE_DUE' => (
      text: 'Service due',
      bg: const Color(0xFFFFF3D6),
      fg: const Color(0xFF8A5A00),
    ),
    'ON_TRIP' => (
      text: 'On another trip',
      bg: const Color(0xFFFBE3E0),
      fg: const Color(0xFFB03A2E),
    ),
    _ => (text: s, bg: const Color(0xFFEAEFF7), fg: const Color(0xFF3B4B66)),
  };

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final list = ref.watch(rideVehiclesProvider);
    final tone = widget.tone;
    return list.when(
      loading: _busy,
      error: (e, _) => WorkNote(
        key: const ValueKey('vehicles-problem'),
        kind: WorkNoteKind.warning,
        icon: HugeIconsStroke.alert02,
        text: rideErrorText(e, fallback: 'The vehicles did not load.'),
      ),
      data: (l) {
        final current = l.vehicles
            .where((v) => v.status == 'ASSIGNED')
            .firstOrNull;
        final chosen = l.vehicles.where((v) => v.id == _pick).firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Assign vehicle',
              style: TextStyle(color: tone.seed, fontWeight: FontWeight.w700),
            ),
            Text(
              '${widget.trip.route} · ${_time(widget.trip.departureAt)}',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            for (final v in l.vehicles)
              _vehicleRow(
                v,
                colors,
                tone,
                _pick == v.id || (_pick == null && v.id == current?.id),
              ),
            _Card(
              colors: colors,
              child: Row(
                children: [
                  Icon(HugeIconsStroke.user, color: tone.seed),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Driver ${l.driver ?? '—'}',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Licence ${l.driverOk ? 'valid' : 'not confirmed'} · rested ${l.rested == null ? '—' : '${l.rested} h'}',
                          key: const ValueKey('driver-line'),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_done != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: WorkNote(
                  key: const ValueKey('vehicle-done'),
                  kind: WorkNoteKind.confirmed,
                  icon: HugeIconsStroke.checkmarkCircle02,
                  text: _done!,
                ),
              ),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: WorkNote(
                  key: const ValueKey('vehicle-problem'),
                  kind: WorkNoteKind.warning,
                  icon: HugeIconsStroke.alert02,
                  text: _problem!,
                ),
              ),
            if (chosen != null && chosen.id != current?.id) ...[
              const WorkNote(
                key: ValueKey('vehicle-warning'),
                kind: WorkNoteKind.warning,
                icon: HugeIconsStroke.clock01,
                text:
                    'Changing the vehicle moves the seat holds. Not applied until the server confirms.',
              ),
              const SizedBox(height: 10),
              WorkButton(
                key: const ValueKey('vehicle-assign'),
                label: _working ? 'Assigning…' : 'Assign ${chosen.name}',
                tone: tone,
                onTap: _working ? null : () => _assign(chosen),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _vehicleRow(
    RideVehicle v,
    dynamic colors,
    WorkTone tone,
    bool selected,
  ) {
    final p = _pill(v.status);
    return AzChoice(
      selected: selected,
      child: GestureDetector(
        key: ValueKey('vehicle-${v.id}'),
        onTap: v.status == 'ON_TRIP'
            ? null
            : () => setState(() => _pick = v.id),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: colors.surface as Color,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(36),
              side: BorderSide(
                color: selected ? tone.seed : colors.border as Color,
                width: selected ? 2 : 1,
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(HugeIconsStroke.bus01, color: tone.seed),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.name,
                      style: TextStyle(
                        color: colors.textPrimary as Color,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${v.plate} · ${v.seats} seats',
                      style: TextStyle(
                        color: colors.textSecondary as Color,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                key: ValueKey('vehicle-pill-${v.id}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: p.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  p.text,
                  style: TextStyle(
                    color: p.fg,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
