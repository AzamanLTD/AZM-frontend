// lib/work/ride/ride_live_section.dart
// =============================================================================
// TRIP HUB against the real server (Work mode, Ride). See ride_live_data.dart
// for the routes. Each view appears only with the right its route asks for:
//
//   Trip     the day's trips from the conductor's own list (works offline),
//            with what is confirmed and what is still waiting to be sent
//   Seats    the vehicle's real seat map and a cash sale with its ticket
//   Summary  seats, boarding and counter cash as the server counts them
//   Vehicle  the fleet, to read
//
// A number the server did not give is "—". Nothing reads as boarded, sold or
// sent before the server has said so.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/router/route_registry.dart';
import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/checkin_qr_screen.dart'
    show CheckInCode;
import 'package:azaman/screens/marketplace/ride_crew_screen.dart'
    show RideCrewTripScreen, crewStatusLabel;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/ride_crew_service.dart'
    show rideWorkplaceProvider, RideCrewService;
import 'package:azaman/work/ride/ride_live_data.dart';
import 'repair_journal.dart';
import 'package:azaman/work/shop/shop_data.dart' show ghsText, pesewasOf;
import 'package:azaman/business_ride/trip_bits.dart'
    show answerSeats, seeUnpaid;
import 'package:azaman/business_ride/trip_data.dart' show dayAndClock;
import 'package:azaman/business_ride/unpaid_seats_screen.dart';
import 'package:azaman/widgets/nav_transitions.dart'
    show pushWithVerticalTransition;
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

final rideStationProvider = StateProvider.autoDispose
    .family<RideLiveView?, String>((ref, id) => null);

enum RideLiveView { trip, seats, summary, vehicle }

bool _canSell(StaffAccess a) => a.can('transit.counter.sell');
bool _canSeeManifest(StaffAccess a) => a.can('transit.manifests.view');

/// The views this worker's rights open, matching the server's own checks.
List<RideLiveView> rideLiveViewsFor(StaffAccess a) => [
  if (a.canViewManifest) RideLiveView.trip,
  if (_canSell(a)) RideLiveView.seats,
  if ((a.canRunTrips || _canSell(a)) &&
      a.canAny(const ['transit.trips.view', 'transit.trips.manage']))
    RideLiveView.summary,
  if (a.canAssignVehicles && a.can('transit.fleet.view')) RideLiveView.vehicle,
];

String _hm(DateTime? t) => t == null
    ? '—'
    : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _n(int? v) => v?.toString() ?? '—';

/// Seats the server has confirmed as boarded.
int crewConfirmedSeats(CrewTrip t) => t.passengers
    .where((p) => p.boarded && !p.boardedHere)
    .fold(0, (n, p) => n + p.seats.length);

/// Seats boarded on this phone that the server has not confirmed.
int crewWaitingSeats(CrewTrip t) => t.passengers
    .where((p) => p.boardedHere)
    .fold(0, (n, p) => n + p.seats.length);

typedef _TripChoice = ({
  String id,
  String route,
  DateTime? departureAt,
  String status,
});

/// The trip to open first: one boarding now, else the next not finished.
_TripChoice? _firstTrip(List<_TripChoice> trips) {
  const finished = {'ARRIVED', 'COMPLETED', 'CANCELLED'};
  return trips.where((t) => t.status == 'BOARDING').firstOrNull ??
      trips.where((t) => !finished.contains(t.status)).firstOrNull ??
      trips.lastOrNull;
}

class RideLiveSection extends ConsumerWidget {
  const RideLiveSection({super.key, required this.access, required this.tone});
  final StaffAccess access;
  final WorkTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workplace = ref.watch(rideWorkplaceProvider);
    final user = ref.watch(authProvider.select((session) => session.user?.id));
    if (workplace == null ||
        workplace.trim().isEmpty ||
        workplace != access.business.id) {
      return _warning(
        access.canViewManifest ? 'manifest-error' : 'live-workplace-error',
        'Select this operator in Work to open its trips.',
      );
    }
    // Keep passenger details, a pending sale and crew subscriptions with
    // the worker who opened this station, even at the same operator.
    return _RideStation(
      key: ValueKey((workplace, user, _canSell(access))),
      access: access,
      tone: tone,
    );
  }
}

class _RideStation extends ConsumerStatefulWidget {
  const _RideStation({super.key, required this.access, required this.tone});
  final StaffAccess access;
  final WorkTone tone;

  @override
  ConsumerState<_RideStation> createState() => _RideStationState();
}

class _RideStationState extends ConsumerState<_RideStation> {
  void _select(RideLiveView v) =>
      ref.read(rideStationProvider(widget.access.business.id).notifier).state =
          v;
  String? _tripId;
  final _desk = RideCounterDesk();
  ProviderSubscription<RideCrewController>? _crew;

  @override
  void initState() {
    super.initState();
    _syncCrew();
  }

  @override
  void didUpdateWidget(_RideStation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.access.canRunTrips != widget.access.canRunTrips) _syncCrew();
  }

  void _syncCrew() {
    _crew?.close();
    _crew = null;
    if (!widget.access.canRunTrips) return;
    _crew = ref.listenManual(rideCrewProvider.notifier, (_, controller) {
      Future.microtask(() {
        if (mounted &&
            widget.access.canRunTrips &&
            ref.read(rideWorkplaceProvider) == widget.access.business.id &&
            identical(ref.read(rideCrewProvider.notifier), controller)) {
          controller.load();
        }
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _desk.dispose();
    super.dispose();
  }

  void _pickTrip(String id) => setState(() => _tripId = id);

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final views = rideLiveViewsFor(widget.access);
    if (views.isEmpty) return const SizedBox.shrink();
    final picked = ref.watch(rideStationProvider(widget.access.business.id));
    final view = views.contains(picked) ? picked! : views.first;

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
            child: Row(
              children: [
                for (final v in views)
                  Expanded(child: _segment(v, v == view, colors)),
              ],
            ),
          ),
        switch (view) {
          RideLiveView.trip when !widget.access.canRunTrips => _ManifestReader(
            businessId: widget.access.business.id,
            tone: widget.tone,
            tripId: _tripId,
            onTrip: _pickTrip,
          ),
          RideLiveView.trip => _TripView(
            access: widget.access,
            tone: widget.tone,
            tripId: _tripId,
            onTrip: _pickTrip,
            onSell: views.contains(RideLiveView.seats)
                ? () => _select(RideLiveView.seats)
                : null,
          ),
          RideLiveView.seats => _SeatsView(
            key: ObjectKey(_desk),
            access: widget.access,
            tone: widget.tone,
            desk: _desk,
            tripId: _tripId,
            onTrip: _pickTrip,
          ),
          RideLiveView.summary => _SummaryView(
            access: widget.access,
            tone: widget.tone,
            tripId: _tripId,
            onTrip: _pickTrip,
          ),
          RideLiveView.vehicle => RideFleetView(
            access: widget.access,
            mayMaintain: widget.access.can('transit.maintenance.manage'),
          ),
        },
      ],
    );
  }

  Widget _segment(RideLiveView v, bool on, AzamanColors colors) {
    final label = switch (v) {
      RideLiveView.trip => 'Trip',
      RideLiveView.seats => 'Seats',
      RideLiveView.summary => 'Summary',
      RideLiveView.vehicle => 'Vehicle',
    };
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        key: ValueKey('live-view-${v.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _select(v),
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? widget.tone.seed : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: on ? Colors.white : colors.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
            ),
          ),
        ),
      ),
    );
  }
}

// ── shared bits ─────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  const _Card({super.key, required this.colors, required this.child});
  final AzamanColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    margin: const EdgeInsets.only(bottom: 12),
    decoration: ShapeDecoration(
      color: colors.surface,
      shape: ContinuousRectangleBorder(
        borderRadius: BorderRadius.circular(40),
        side: BorderSide(color: colors.border),
      ),
    ),
    child: child,
  );
}

const _spinner = Padding(
  padding: EdgeInsets.all(32),
  child: AzLoadingRows(rows: 3),
);

Widget _warning(String key, String text) => WorkNote(
  key: ValueKey(key),
  kind: WorkNoteKind.warning,
  icon: HugeIconsStroke.alert02,
  text: text,
);

Widget _info(String key, String text) => WorkNote(
  key: ValueKey(key),
  kind: WorkNoteKind.info,
  icon: HugeIconsStroke.informationCircle,
  text: text,
);

Widget _problem(String key, String text, VoidCallback retry) => Column(
  children: [
    _warning(key, text),
    const SizedBox(height: 12),
    WorkButton(
      key: ValueKey('$key-retry'),
      label: 'Try again',
      kind: WorkButtonKind.quiet,
      onTap: retry,
    ),
  ],
);

/// Nothing to show, confirmed by the server.
Widget _nothing(String key, String text, VoidCallback refresh) => Column(
  children: [
    _info(key, text),
    const SizedBox(height: 12),
    WorkButton(
      key: ValueKey('$key-refresh'),
      label: 'Refresh',
      kind: WorkButtonKind.quiet,
      onTap: refresh,
    ),
  ],
);

Widget _figure(AzamanColors colors, String label, String value, String key) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: colors.textSecondary)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              key: ValueKey(key),
              textAlign: TextAlign.end,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );

Widget _field(
  AzamanColors colors,
  String key,
  TextEditingController controller,
  String label, {
  required VoidCallback onChanged,
  bool caps = false,
  bool enabled = true,
  TextInputType? keyboard,
}) => TextField(
  key: ValueKey(key),
  controller: controller,
  enabled: enabled,
  keyboardType: keyboard,
  autocorrect: false,
  textCapitalization: caps
      ? TextCapitalization.characters
      : TextCapitalization.words,
  onChanged: (_) => onChanged(),
  style: TextStyle(color: colors.textPrimary),
  decoration: InputDecoration(
    labelText: label,
    filled: true,
    fillColor: colors.background,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: colors.border),
    ),
  ),
);

/// The day's departures, when there is more than one to choose from.
class _TripPicker extends StatelessWidget {
  const _TripPicker({
    required this.trips,
    required this.selected,
    required this.colors,
    required this.tone,
    required this.onPick,
  });
  final List<_TripChoice> trips;
  final String selected;
  final AzamanColors colors;
  final WorkTone tone;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    if (trips.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final t in trips)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _chip(t, t.id == selected),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chip(_TripChoice t, bool on) => Semantics(
    button: true,
    selected: on,
    child: GestureDetector(
      key: ValueKey('live-trip-${t.id}'),
      onTap: () => onPick(t.id),
      child: Container(
        height: 48,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: on ? tone.seed : colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? tone.seed : colors.border),
        ),
        child: Text(
          '${_hm(t.departureAt)} · ${t.route}',
          style: TextStyle(
            color: on ? Colors.white : colors.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      ),
    ),
  );
}

_TripChoice _crewChoice(CrewTrip t) => (
  id: t.id,
  route: '${t.origin} to ${t.destination}',
  departureAt: t.departureAt,
  status: t.status,
);

_TripChoice _counterChoice(CounterTrip t) => (
  id: t.id,
  route: '${t.origin} to ${t.destination}',
  departureAt: t.departureAt,
  status: t.status,
);

// ── Trip ────────────────────────────────────────────────────────────────────

// Loading the crew controller replays offline writes. View-only staff must
// read the scoped manifest directly and never inherit the crew cache.
final _manifestDay = FutureProvider.autoDispose.family<List<CrewTrip>, String>((
  ref,
  id,
) {
  ref.watch(authProvider.select((session) => session.user?.id));
  if (id.trim().isEmpty || ref.watch(rideWorkplaceProvider) != id) {
    throw StateError('Missing workplace');
  }
  return RideCrewService(
    ref.watch(apiClientProvider),
    workplaceId: id,
  ).today(DateTime.now());
}, dependencies: [rideWorkplaceProvider]);

class _ManifestReader extends ConsumerWidget {
  const _ManifestReader({
    required this.businessId,
    required this.tone,
    required this.tripId,
    required this.onTrip,
  });
  final String businessId;
  final WorkTone tone;
  final String? tripId;
  final ValueChanged<String> onTrip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _manifestDay(businessId);
    final state = ref.watch(provider);
    void refresh() => ref.invalidate(provider);
    if (state.isLoading) return _spinner;
    if (state.hasError) {
      return _problem(
        'manifest-error',
        'The passenger list could not be loaded.',
        refresh,
      );
    }
    final trips = state.requireValue;
    if (trips.isEmpty) {
      return _nothing(
        'manifest-empty',
        'No trips are scheduled today.',
        refresh,
      );
    }
    final trip = trips.where((t) => t.id == tripId).firstOrNull ?? trips.first;
    final colors = ref.watch(themeProvider).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TripPicker(
          trips: trips.map(_crewChoice).toList(),
          selected: trip.id,
          colors: colors,
          tone: tone,
          onPick: onTrip,
        ),
        _Card(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${trip.origin} to ${trip.destination} · ${_hm(trip.departureAt)}',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (trip.passengers.isEmpty)
                Text(
                  'No passengers booked yet',
                  style: TextStyle(color: colors.textSecondary),
                ),
              for (final passenger in trip.passengers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    "${passenger.seats.isEmpty ? '—' : passenger.seatText} · ${passenger.name ?? '—'}",
                    style: TextStyle(color: colors.textPrimary),
                  ),
                ),
            ],
          ),
        ),
        WorkButton(
          key: const ValueKey('manifest-refresh'),
          label: 'Refresh passenger list',
          kind: WorkButtonKind.quiet,
          onTap: refresh,
        ),
      ],
    );
  }
}

class _TripView extends ConsumerWidget {
  const _TripView({
    required this.access,
    required this.tone,
    required this.tripId,
    required this.onTrip,
    required this.onSell,
  });
  final StaffAccess access;
  final WorkTone tone;
  final String? tripId;
  final ValueChanged<String> onTrip;
  final VoidCallback? onSell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final s = ref.watch(rideCrewProvider);
    void reload() => ref.read(rideCrewProvider.notifier).load();

    if (s.loadError != null) {
      return _problem('live-trips-problem', s.loadError!, reload);
    }
    if (s.trips.isEmpty) {
      if (s.offline && !s.loading) {
        return _problem(
          'live-trips-offline',
          'No connection, and no trip list on this phone yet. Open this once with a signal before you go to the yard.',
          reload,
        );
      }
      // Until a list has arrived, an empty day is not known.
      if (s.loading || s.downloadedAt == null) return _spinner;
      return _nothing(
        'live-trips-none',
        'No trips are scheduled today.',
        reload,
      );
    }

    final choices = s.trips.map(_crewChoice).toList();
    final trip = s.trip(tripId ?? '') ?? s.trip(_firstTrip(choices)!.id)!;
    final booked = trip.seatsBooked;
    final confirmed = crewConfirmedSeats(trip);
    final waiting = crewWaitingSeats(trip);
    final statusWaiting = s.queue.any(
      (q) => q.kind == 'status' && q.tripId == trip.id,
    );
    final status = crewStatusLabel(trip.status);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sync(s, colors, ref),
        const SizedBox(height: 12),
        _TripPicker(
          trips: choices,
          selected: trip.id,
          colors: colors,
          tone: tone,
          onPick: onTrip,
        ),
        _Card(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                statusWaiting ? '$status on this phone, not sent yet' : status,
                key: const ValueKey('live-trip-status'),
                style: TextStyle(color: tone.seed, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                '${trip.origin} to ${trip.destination} · ${_hm(trip.departureAt)}',
                key: const ValueKey('live-trip-title'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                booked == 0
                    ? 'No passengers booked yet'
                    : '$confirmed of $booked booked seats boarded',
                key: const ValueKey('live-boarded'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (booked > 0) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (confirmed / booked).clamp(0.0, 1.0),
                    minHeight: 8,
                    color: tone.seed,
                    backgroundColor: colors.border,
                  ),
                ),
              ],
              if (waiting > 0) ...[
                const SizedBox(height: 8),
                Text(
                  '$waiting more scanned on this phone, not confirmed yet',
                  key: const ValueKey('live-boarded-waiting'),
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        WorkButton(
          key: const ValueKey('live-open-trip'),
          label: access.can('transit.manifests.manage')
              ? 'Board and update trip'
              : access.can('transit.trips.manage')
              ? 'Update trip'
              : 'View trip',
          tone: tone,
          icon: HugeIconsStroke.qrCode,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => RideCrewTripScreen(tripId: trip.id),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (onSell != null && !trip.hasLeft) ...[
          WorkButton(
            key: const ValueKey('live-sell'),
            label: 'Sell a seat',
            kind: WorkButtonKind.quiet,
            icon: HugeIconsStroke.ticket01,
            onTap: () {
              onTrip(trip.id);
              onSell!();
            },
          ),
          const SizedBox(height: 10),
        ],
        WorkButton(
          key: const ValueKey('live-all-trips'),
          label: 'All trips today',
          kind: WorkButtonKind.quiet,
          icon: HugeIconsStroke.bus01,
          onTap: () => context.push('/marketplace/business/trips'),
        ),
        if (access.can('transit.manifests.manage')) ...[
          const SizedBox(height: 14),
          _PaperTicket(key: ValueKey('paper-${trip.id}'), tripId: trip.id),
        ],
      ],
    );
  }

  /// Whether this phone and the server agree, and since when.
  Widget _sync(RideCrewState s, AzamanColors colors, WidgetRef ref) {
    final n = s.queue.length;
    final updates = '$n update${n == 1 ? '' : 's'}';
    if (n > 0) {
      return Column(
        children: [
          WorkNote(
            key: const ValueKey('live-sync'),
            kind: WorkNoteKind.pending,
            icon: HugeIconsStroke.cloudUpload,
            text: s.syncing
                ? 'Sending $updates…'
                : '$updates on this phone, not sent yet.${s.offline ? ' No connection.' : ''}',
          ),
          if (!s.syncing) ...[
            const SizedBox(height: 8),
            WorkButton(
              key: const ValueKey('live-send-now'),
              label: 'Send now',
              kind: WorkButtonKind.quiet,
              onTap: () => ref.read(rideCrewProvider.notifier).flush(),
            ),
          ],
        ],
      );
    }
    void reload() => ref.read(rideCrewProvider.notifier).load();
    if (s.offline) {
      return _problem(
        'live-sync',
        'No connection. This list is from ${_hm(s.downloadedAt)} and may have changed since.',
        reload,
      );
    }
    return Row(
      key: const ValueKey('live-sync'),
      children: [
        Expanded(
          child: Text(
            s.loading
                ? 'Updating…'
                : 'Passenger list from ${_hm(s.downloadedAt)}',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ),
        TextButton(
          key: const ValueKey('live-refresh'),
          onPressed: s.loading ? null : reload,
          child: const Text('Refresh'),
        ),
      ],
    );
  }
}

/// Boarding a paper ticket sold at the counter: its reference and code.
class _PaperTicket extends ConsumerStatefulWidget {
  const _PaperTicket({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<_PaperTicket> createState() => _PaperTicketState();
}

class _PaperTicketState extends ConsumerState<_PaperTicket> {
  final _ref = TextEditingController();
  final _code = TextEditingController();
  bool _working = false;
  String? _refusal;
  String? _done;

  @override
  void dispose() {
    _ref.dispose();
    _code.dispose();
    super.dispose();
  }

  String? get _bookingRef => readTicketReference(_ref.text);

  String get _ticketCode => _code.text.trim().toUpperCase();

  bool get _ready =>
      _bookingRef != null && RegExp(r'^[A-Z0-9]{6}$').hasMatch(_ticketCode);

  bool _onTrip(String bookingRef) =>
      ref
          .read(rideCrewProvider)
          .trip(widget.tripId)
          ?.passengers
          .any((p) => p.bookingRef.toUpperCase() == bookingRef) ??
      false;

  Future<void> _board() async {
    final bookingRef = _bookingRef;
    if (_working || !_ready || bookingRef == null) return;
    final code = _ticketCode;
    final crew = ref.read(rideCrewProvider.notifier);
    final service = ref.read(rideLiveServiceProvider);
    FocusScope.of(context).unfocus();
    setState(() {
      _working = true;
      _refusal = null;
      _done = null;
    });
    String? refusal;
    String? done;
    try {
      // The server accepts a ticket for any of the operator's trips, so this
      // trip's list is checked first. A ticket sold a minute ago may be newer
      // than the phone's copy.
      if (!_onTrip(bookingRef)) await crew.load();
      if (!mounted) return;
      if (!_onTrip(bookingRef)) {
        refusal = ref.read(rideCrewProvider).offline
            ? 'No connection, and this ticket is not on the list saved on this phone. Nobody was boarded.'
            : 'This ticket is not on this trip’s passenger list. Nobody was boarded.';
      } else {
        final seats = await service.boardTicket(bookingRef, code);
        done =
            'Boarded. Confirmed by the server.${seats.isEmpty ? '' : ' Seat ${seats.join(', ')}.'}';
      }
    } catch (e) {
      refusal = e is ApiException && !rideOutcomeUnknown(e)
          ? e.message
          : 'No clear answer from the server. Try the same ticket again: it cannot be boarded twice.';
    }
    if (!mounted) return;
    setState(() {
      _working = false;
      _refusal = refusal;
      _done = done;
      if (done != null) {
        _ref.clear();
        _code.clear();
      }
    });
    if (done != null) await crew.load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    void changed() => setState(() {});
    return _Card(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Board a paper ticket',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'For a seat sold at the counter. Needs a signal.',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 10),
          _field(
            colors,
            'paper-ref',
            _ref,
            'Ticket number (AZM-…)',
            onChanged: changed,
            enabled: !_working,
            caps: true,
          ),
          const SizedBox(height: 8),
          _field(
            colors,
            'paper-code',
            _code,
            '6-character code',
            onChanged: changed,
            enabled: !_working,
            caps: true,
          ),
          const SizedBox(height: 10),
          if (_refusal != null) ...[
            _warning('paper-problem', _refusal!),
            const SizedBox(height: 10),
          ],
          if (_done != null) ...[
            WorkNote(
              key: const ValueKey('paper-done'),
              kind: WorkNoteKind.confirmed,
              icon: HugeIconsStroke.checkmarkCircle02,
              text: _done!,
            ),
            const SizedBox(height: 10),
          ],
          WorkButton(
            key: const ValueKey('paper-board'),
            label: _working ? 'Checking…' : 'Board this ticket',
            kind: WorkButtonKind.quiet,
            onTap: _working || !_ready ? null : _board,
          ),
        ],
      ),
    );
  }
}

// ── Seats ───────────────────────────────────────────────────────────────────

class _SeatsView extends ConsumerStatefulWidget {
  const _SeatsView({
    super.key,
    required this.access,
    required this.tone,
    required this.desk,
    required this.tripId,
    required this.onTrip,
  });
  final StaffAccess access;
  final WorkTone tone;
  final RideCounterDesk desk;
  final String? tripId;
  final ValueChanged<String> onTrip;

  @override
  ConsumerState<_SeatsView> createState() => _SeatsViewState();
}

class _SeatsViewState extends ConsumerState<_SeatsView> {
  final _picked = <String>{};
  String? _pickedFor;
  final _name = TextEditingController();
  final _phone = TextEditingController();

  RideCounterDesk get _desk => widget.desk;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _refresh(String tripId) {
    if (!mounted) return;
    ref.invalidate(counterTripsProvider);
    ref.invalidate(
      counterSeatsProvider((ref.read(rideLiveServiceProvider), tripId)),
    );
    ref.invalidate(rideReportProvider(tripId));
    if (widget.access.canRunTrips) ref.read(rideCrewProvider.notifier).load();
  }

  Future<void> _sell(
    CounterTrip trip,
    CounterSeatMap reviewed,
    List<String> seats,
    int total,
  ) async {
    final desk = _desk;
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final service = ref.read(rideLiveServiceProvider);
    final ok = await AzamanConfirmSheet.show(
      context,
      title: '${ghsText(total)} cash received?',
      message:
          'Seat ${seats.join(', ')}, ${trip.origin} to ${trip.destination} at ${_hm(trip.departureAt)}, for $name. The sale is recorded at once and cannot be undone on this phone.',
      confirmLabel: 'Cash received',
      cancelLabel: 'Not yet',
      confirmKey: const ValueKey('live-cash-yes'),
      cancelKey: const ValueKey('live-cash-no'),
    );
    if (ok != true ||
        !mounted ||
        !_canSell(widget.access) ||
        ref.read(rideWorkplaceProvider) != widget.access.business.id ||
        !identical(service, ref.read(rideLiveServiceProvider))) {
      return;
    }
    // The seat map can refresh while the cash prompt is on top. Only
    // submit the trip, seats and amount the worker actually confirmed.
    final trips = ref.read(counterTripsProvider(service)).asData?.value;
    final current = trips?.where((t) => t.id == trip.id).firstOrNull;
    final map = ref
        .read(counterSeatsProvider((service, trip.id)))
        .asData
        ?.value;
    if (_pickedFor != trip.id ||
        current == null ||
        !current.sellable ||
        current.departureAt != trip.departureAt ||
        current.vehicleId != trip.vehicleId ||
        current.origin != trip.origin ||
        current.destination != trip.destination ||
        map == null ||
        map.totalFor(seats) != total ||
        !map.agreesWith(reviewed, seats)) {
      setState(() {
        desk.problem =
            'The departure or seats changed. Nothing was sold. Check the seats and fare again.';
      });
      return;
    }
    await desk.sell(
      service,
      tripId: trip.id,
      seats: seats,
      buyerName: name,
      buyerPhone: phone,
      total: total,
      departureAt: trip.departureAt,
      vehicleId: trip.vehicleId,
      reviewed: reviewed,
    );
    _refresh(trip.id);
  }

  Future<void> _check() async {
    final tripId = _desk.unsure?.tripId;
    await _desk.check(
      ref.read(rideLiveServiceProvider),
      canSeeManifest: _canSeeManifest(widget.access),
    );
    if (tripId != null) _refresh(tripId);
  }

  void _next() {
    _desk.next();
    setState(() {
      _picked.clear();
      _name.clear();
      _phone.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final trips = ref.watch(
      counterTripsProvider(ref.watch(rideLiveServiceProvider)),
    );
    return ListenableBuilder(
      listenable: _desk,
      builder: (context, _) {
        final ticket = _desk.ticket;
        if (ticket != null) return _ticketCard(ticket, colors);
        final unsure = _desk.unsure;
        if (unsure != null) return _unsureCard(unsure);
        return trips.when(
          loading: () => _spinner,
          error: (e, _) => _problem(
            'live-counter-problem',
            rideLiveError(e, 'Today’s departures'),
            () => ref.invalidate(counterTripsProvider),
          ),
          data: (list) =>
              _CounterBody(build: (ref) => _counter(ref, list, colors)),
        );
      },
    );
  }

  Widget _counter(WidgetRef ref, List<CounterTrip> trips, AzamanColors colors) {
    if (trips.isEmpty) {
      return _nothing(
        'live-counter-none',
        'No departures are left to sell today.',
        () => ref.invalidate(counterTripsProvider),
      );
    }
    final wanted = trips.where((t) => t.id == widget.tripId).firstOrNull;
    final trip = wanted ?? trips.first;
    // Seats picked on one coach mean nothing on another.
    if (_pickedFor != trip.id) {
      _pickedFor = trip.id;
      _picked.clear();
    }
    final vehicle = [
      trip.vehicleType,
      trip.plate,
    ].whereType<String>().join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TripPicker(
          trips: trips.map(_counterChoice).toList(),
          selected: trip.id,
          colors: colors,
          tone: widget.tone,
          onPick: _desk.working ? (_) {} : widget.onTrip,
        ),
        if (widget.tripId != null && wanted == null) ...[
          _info(
            'live-trip-not-on-sale',
            'The trip you had open is not on sale. This is another departure.',
          ),
          const SizedBox(height: 12),
        ],
        Text(
          '${trip.origin} to ${trip.destination} · ${_hm(trip.departureAt)}',
          key: const ValueKey('live-sell-title'),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          '${vehicle.isEmpty ? 'Vehicle —' : vehicle} · ${_n(trip.available)} of ${_n(trip.capacity)} seats left',
          key: const ValueKey('live-sell-line'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (!trip.sellable)
          _warning(
            'live-no-fare',
            'This trip has no cedi fare, so it cannot be sold here. Ask a manager to set one.',
          )
        else
          ref
              .watch(
                counterSeatsProvider((
                  ref.watch(rideLiveServiceProvider),
                  trip.id,
                )),
              )
              .when(
                loading: () => _spinner,
                error: (e, _) => _problem(
                  'live-seats-problem',
                  rideLiveError(e, 'The seat map'),
                  () => ref.invalidate(
                    counterSeatsProvider((
                      ref.read(rideLiveServiceProvider),
                      trip.id,
                    )),
                  ),
                ),
                data: (map) => _sale(trip, map, colors),
              ),
      ],
    );
  }

  Widget _sale(CounterTrip trip, CounterSeatMap map, AzamanColors colors) {
    void reload() => ref.invalidate(
      counterSeatsProvider((ref.read(rideLiveServiceProvider), trip.id)),
    );
    if (!map.seats.any((s) => !s.space)) {
      return _problem(
        'live-no-seat-map',
        'This vehicle has no seat map, so seats cannot be sold here. Ask a manager to add one.',
        reload,
      );
    }
    // A picked seat that has gone since is no longer in the sale.
    final seats = [
      for (final s in map.seats)
        if (s.free && _picked.contains(s.id)) s.id,
    ];
    final lost = _picked.length > seats.length;
    final total = seats.isEmpty ? null : map.totalFor(seats);
    final phone = _phone.text.trim();
    final missing = seats.isEmpty
        ? 'Pick a seat to start.'
        : total == null
        ? 'A picked seat has no cedi fare. Pick another.'
        : _name.text.trim().isEmpty
        ? 'Enter the buyer’s name.'
        : phone.isNotEmpty && !ridePhoneOk(phone)
        ? 'That phone number does not look right.'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RideSeatPlan(
          map: map,
          picked: seats.toSet(),
          colors: colors,
          seed: widget.tone.seed,
          onTap: _desk.working
              ? null
              : (id) => setState(() {
                  _picked.retainAll(seats);
                  if (_picked.contains(id)) {
                    _picked.remove(id);
                  } else if (_picked.length < kRideMaxSeatsPerSale) {
                    _picked.add(id);
                  }
                }),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Outlined is free. Amber is held. Grey is sold or closed.',
                style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
              ),
            ),
            TextButton(
              key: const ValueKey('live-seats-refresh'),
              onPressed: _desk.working ? null : reload,
              child: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (lost) ...[
          _warning(
            'live-seat-lost',
            'A seat you picked is no longer free and was removed.',
          ),
          const SizedBox(height: 10),
        ],
        _Card(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _figure(
                colors,
                seats.isEmpty ? 'No seat picked' : 'Seat ${seats.join(', ')}',
                ghsText(total),
                'live-total',
              ),
              const SizedBox(height: 8),
              _field(
                colors,
                'live-name',
                _name,
                'Buyer’s name',
                enabled: !_desk.working,
                keyboard: TextInputType.name,
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 8),
              _field(
                colors,
                'live-phone',
                _phone,
                'Phone (optional)',
                enabled: !_desk.working,
                keyboard: TextInputType.phone,
                onChanged: () => setState(() {}),
              ),
              if (missing != null) ...[
                const SizedBox(height: 8),
                Text(
                  missing,
                  key: const ValueKey('live-missing'),
                  style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
        if (_desk.problem != null) ...[
          _warning('live-sale-problem', _desk.problem!),
          const SizedBox(height: 10),
        ],
        WorkButton(
          key: const ValueKey('live-cash'),
          label: _desk.working ? 'Recording the sale…' : 'Sell for cash',
          tone: widget.tone,
          icon: HugeIconsStroke.money01,
          onTap: _desk.working || missing != null || total == null
              ? null
              : () => _sell(trip, map, seats, total),
        ),
        const SizedBox(height: 8),
        Text(
          'Cash only on this phone. The cash is your company’s; Azaman records it and never holds it.',
          key: const ValueKey('live-cash-only'),
          style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
        ),
      ],
    );
  }

  Widget _unsureCard(UnsureSale u) => Column(
    children: [
      _warning(
        'live-unsure',
        _desk.checkNote ??
            'No clear answer from the server, so it is not known whether seat ${u.seats.join(', ')} was sold to ${u.buyerName}. Check before you sell again or hand the cash back.',
      ),
      const SizedBox(height: 12),
      WorkButton(
        key: const ValueKey('live-check'),
        label: _desk.working ? 'Checking…' : 'Check this sale',
        tone: widget.tone,
        onTap: _desk.working ? null : _check,
      ),
      if (_desk.unsureSold) ...[
        const SizedBox(height: 10),
        WorkButton(
          key: const ValueKey('live-unsure-close'),
          label: 'A manager is checking it',
          kind: WorkButtonKind.quiet,
          onTap: _desk.working ? null : _next,
        ),
      ],
    ],
  );

  Widget _ticketCard(CounterTicket t, AzamanColors colors) {
    TextStyle big(double size, [double spacing = 0]) => TextStyle(
      color: colors.textPrimary,
      fontSize: size,
      letterSpacing: spacing,
      fontWeight: FontWeight.w800,
    );
    final small = TextStyle(color: colors.textSecondary, fontSize: 13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WorkNote(
          key: ValueKey('live-sold'),
          kind: WorkNoteKind.confirmed,
          icon: HugeIconsStroke.checkmarkCircle02,
          text: 'Sold. Confirmed by the server.',
        ),
        const SizedBox(height: 12),
        _Card(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${t.origin} to ${t.destination} · ${_hm(t.departureAt)}',
                style: big(18),
              ),
              const SizedBox(height: 8),
              _figure(
                colors,
                'Seat',
                t.seats.isEmpty ? '—' : t.seats.join(', '),
                'live-ticket-seats',
              ),
              _figure(colors, 'Buyer', t.buyerName ?? '—', 'live-ticket-name'),
              _figure(
                colors,
                'Cash taken',
                ghsText(t.total),
                'live-ticket-total',
              ),
              const Divider(height: 20),
              if (t.qr != null) ...[
                Center(
                  child: Semantics(
                    label: 'Counter ticket code for the conductor to scan',
                    image: true,
                    excludeSemantics: true,
                    child: CheckInCode(
                      key: const ValueKey('live-ticket-qr'),
                      payload: t.qr!,
                      size: 200,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Text('Ticket number', style: small),
              SelectableText(
                t.bookingRef,
                key: const ValueKey('live-ticket-ref'),
                style: big(20),
              ),
              const SizedBox(height: 8),
              Text('Code', style: small),
              SelectableText(
                t.code ?? '—',
                key: const ValueKey('live-ticket-code'),
                style: big(28, 4),
              ),
            ],
          ),
        ),
        _info(
          'live-ticket-help',
          t.qr == null
              ? 'Write both on the passenger’s ticket. The conductor needs them for boarding. No SMS was sent.'
              : 'Let the passenger photograph the code, or write the reference and code on their ticket. The conductor scans or types it, with a signal. No SMS was sent.',
        ),
        const SizedBox(height: 12),
        WorkButton(
          key: const ValueKey('live-next'),
          label: 'Next passenger',
          tone: widget.tone,
          onTap: _next,
        ),
      ],
    );
  }
}

/// Gives the counter its own [WidgetRef], so the seat map is watched from a
/// widget's own build and not from inside a listener's.
class _CounterBody extends ConsumerWidget {
  const _CounterBody({required Widget Function(WidgetRef) build})
    : _build = build;
  final Widget Function(WidgetRef) _build;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _build(ref);
}

/// The vehicle's seats where its own map puts them. The owner's counter uses
/// it too.
class RideSeatPlan extends StatelessWidget {
  const RideSeatPlan({
    super.key,
    required this.map,
    required this.picked,
    required this.colors,
    required this.seed,
    required this.onTap,
    this.onSeed = Colors.white,
  });
  final CounterSeatMap map;
  final Set<String> picked;
  final AzamanColors colors;

  /// Behind a picked seat, and the ink on it.
  final Color seed;
  final Color onSeed;
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    final at = {
      for (final s in map.seats)
        if (s.row != null && s.col != null) (s.row!, s.col!): s,
    };
    // A map without places (or with two seats in one) is shown as a plain
    // list, so that no seat is ever hidden.
    if (at.length != map.seats.length) {
      return Wrap(
        children: [
          for (final s in map.seats)
            if (!s.space) _cell(s),
        ],
      );
    }
    final rows = {for (final k in at.keys) k.$1}.toList()..sort();
    final cols = {for (final k in at.keys) k.$2}.toList()..sort();
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: box.maxWidth.isFinite ? box.maxWidth : 0,
          ),
          child: Column(
            children: [
              for (final r in rows)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var c = cols.first; c <= cols.last; c++)
                      _cell(at[(r, c)]),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(CounterSeat? s) {
    if (s == null || s.space) return const SizedBox(width: 52, height: 52);
    final mine = picked.contains(s.id);
    final (bg, fg) = mine
        ? (seed, onSeed)
        : s.free
        ? (colors.surface, colors.textPrimary)
        : s.held
        ? (const Color(0xFFFFE9B8), const Color(0xFF8A5A00))
        : (colors.textSecondary.withValues(alpha: 0.12), colors.textSecondary);
    final says = mine
        ? 'picked'
        : s.free
        ? 'free, ${ghsText(s.fare)}'
        : s.held
        ? 'held'
        : s.sold
        ? 'sold'
        : 'closed';
    final tap = s.free && onTap != null ? () => onTap!(s.id) : null;
    return Semantics(
      button: s.free,
      selected: mine,
      label: 'Seat ${s.id}, $says',
      excludeSemantics: true,
      onTap: tap,
      child: GestureDetector(
        key: ValueKey('live-seat-${s.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: bg,
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: s.free && !mine
                      ? BorderSide(color: colors.textSecondary)
                      : BorderSide.none,
                ),
              ),
              child: Center(
                child: Text(
                  s.id,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Summary ─────────────────────────────────────────────────────────────────

class _SummaryView extends ConsumerWidget {
  const _SummaryView({
    required this.access,
    required this.tone,
    required this.tripId,
    required this.onTrip,
  });
  final StaffAccess access;
  final WorkTone tone;
  final String? tripId;
  final ValueChanged<String> onTrip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A conductor's list has the trips that have left; the counter's does not.
    if (access.canRunTrips) {
      final s = ref.watch(rideCrewProvider);
      void reload() => ref.read(rideCrewProvider.notifier).load();
      if (s.trips.isNotEmpty) {
        return _of(ref, s.trips.map(_crewChoice).toList());
      }
      if (s.loadError != null) {
        return _problem('live-summary-problem', s.loadError!, reload);
      }
      if (s.offline && !s.loading) {
        return _problem(
          'live-summary-problem',
          'No connection. Today’s trips did not load.',
          reload,
        );
      }
      if (s.loading || s.downloadedAt == null) return _spinner;
      return _nothing(
        'live-summary-none',
        'No trips are scheduled today.',
        reload,
      );
    }
    void reload() => ref.invalidate(counterTripsProvider);
    return ref
        .watch(counterTripsProvider(ref.watch(rideLiveServiceProvider)))
        .when(
          loading: () => _spinner,
          error: (e, _) => _problem(
            'live-summary-problem',
            rideLiveError(e, 'Today’s departures'),
            reload,
          ),
          data: (trips) => trips.isEmpty
              ? _nothing(
                  'live-summary-none',
                  'No departures are left to sell today. A manager can see trips that have left.',
                  reload,
                )
              : _of(ref, trips.map(_counterChoice).toList()),
        );
  }

  Widget _of(WidgetRef ref, List<_TripChoice> trips) {
    final colors = ref.watch(themeProvider).colors;
    final trip =
        trips.where((t) => t.id == tripId).firstOrNull ?? _firstTrip(trips)!;
    void reload() => ref.invalidate(rideReportProvider(trip.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TripPicker(
          trips: trips,
          selected: trip.id,
          colors: colors,
          tone: tone,
          onPick: onTrip,
        ),
        Text(
          '${trip.route} · ${_hm(trip.departureAt)}',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        ref
            .watch(rideReportProvider(trip.id))
            .when(
              loading: () => _spinner,
              error: (e, _) => _problem(
                'live-report-problem',
                rideLiveError(e, 'The trip summary'),
                reload,
              ),
              skipLoadingOnRefresh: false,
              data: (r) => _report(ref, trip.id, r, colors, reload),
            ),
      ],
    );
  }

  Future<void> _reviewSeats(WidgetRef ref, String id) async {
    final business = access.business.id;
    if (!access.canAny(seeUnpaid) ||
        ref.read(rideWorkplaceProvider) != business) {
      return;
    }
    final service = ref.read(rideLiveServiceProvider);
    final context = ref.context;
    await pushWithVerticalTransition<Object?>(
      context,
      Consumer(
        builder: (context, scope, _) {
          if (!identical(scope.watch(rideLiveServiceProvider), service)) {
            return const Scaffold(
              body: SafeArea(
                child: Column(
                  children: [
                    BackButton(),
                    Text('Your workplace changed. Reopen your trip.'),
                  ],
                ),
              ),
            );
          }
          return UnpaidSeatsScreen(businessId: business, tripId: id);
        },
      ),
    );
    if (context.mounted &&
        identical(ref.read(rideLiveServiceProvider), service)) {
      ref.invalidate(rideReportProvider(id));
    }
  }

  Widget _report(
    WidgetRef ref,
    String id,
    RideTripReport r,
    AzamanColors colors,
    VoidCallback reload,
  ) {
    final unknown = r.amountUnknown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Card(
          colors: colors,
          child: Column(
            children: [
              _figure(
                colors,
                'Seats sold',
                '${_n(r.sold)} of ${_n(r.capacity)}',
                'live-report-sold',
              ),
              _figure(colors, 'Sold in the app', _n(r.app), 'live-report-app'),
              _figure(
                colors,
                'Sold at the counter',
                _n(r.counter),
                'live-report-counter',
              ),
              const Divider(height: 20),
              _figure(colors, 'Boarded', _n(r.boarded), 'live-report-boarded'),
              _figure(
                colors,
                'Not boarded',
                _n(r.notBoarded),
                'live-report-waiting',
              ),
              _figure(
                colors,
                'Cancelled seats',
                _n(r.cancelled),
                'live-report-cancelled',
              ),
              _figure(
                colors,
                'No-show bookings',
                _n(r.noShows),
                'live-report-no-shows',
              ),
              if (r.departed != null ||
                  r.arrived != null ||
                  const {
                    'DEPARTED',
                    'ARRIVED',
                    'COMPLETED',
                  }.contains(r.money.status)) ...[
                const Divider(height: 20),
                _figure(
                  colors,
                  'Departed',
                  dayAndClock(r.departed?.toUtc()),
                  'live-report-departed',
                ),
                _figure(
                  colors,
                  'Arrived',
                  dayAndClock(r.arrived?.toUtc()),
                  'live-report-arrived',
                ),
              ],
              const Divider(height: 20),
              _figure(
                colors,
                'Counter cash, all sellers',
                ghsText(r.counterCash),
                'live-report-cash',
              ),
              if (access.canAny(answerSeats)) ...[
                _figure(
                  colors,
                  'Direct payments confirmed',
                  ghsText(pesewasOf(r.money.direct)),
                  'live-report-direct',
                ),
                _figure(
                  colors,
                  'Partial receipts',
                  ghsText(r.partialReceived),
                  'live-report-partial',
                ),
                _figure(
                  colors,
                  'Remaining fare balance',
                  ghsText(r.remaining),
                  'live-report-outstanding',
                ),
              ],
            ],
          ),
        ),
        if (unknown > 0) ...[
          _warning(
            'live-report-unknown',
            '$unknown booking${unknown == 1 ? ' has' : 's have'} no recorded cedi amount.',
          ),
          const SizedBox(height: 10),
        ],
        _info(
          'live-report-help',
          access.canAny(answerSeats)
              ? 'Cash covers all sellers. Direct payments and partial receipts are shown separately. The reservation list also includes temporary holds.'
              : 'Cash covers all sellers on this trip. Follow your company’s handover process.',
        ),
        const SizedBox(height: 10),
        if (access.canAny(seeUnpaid)) ...[
          WorkButton(
            key: const ValueKey('live-report-unpaid'),
            label: 'Review unpaid reservations',
            kind: WorkButtonKind.quiet,
            onTap: () => _reviewSeats(ref, id),
          ),
          const SizedBox(height: 10),
        ],
        WorkButton(
          key: const ValueKey('live-report-refresh'),
          label: 'Refresh',
          kind: WorkButtonKind.quiet,
          onTap: reload,
        ),
      ],
    );
  }
}

// ── Vehicle ─────────────────────────────────────────────────────────────────

class RideFleetView extends ConsumerWidget {
  const RideFleetView({
    super.key,
    required this.mayMaintain,
    required this.access,
  });
  final StaffAccess access;
  final bool mayMaintain;
  Future<void> _report(
    BuildContext context,
    WidgetRef ref,
    FleetVehicle vehicle,
  ) async {
    final service = ref.read(rideLiveServiceProvider);
    String note = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: Text('Maintenance for ${vehicle.plate ?? vehicle.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'This adds a repair to the fleet schedule for today. The vehicle stays in its current service state.',
                ),
                TextField(
                  maxLength: 500,
                  maxLines: 3,
                  onChanged: (v) => change(() => note = v.trim()),
                  decoration: const InputDecoration(
                    labelText: 'What needs attention?',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: note.isEmpty ? null : () => Navigator.pop(c, true),
              child: const Text('Log repair'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted ||
        ok != true ||
        service != ref.read(rideLiveServiceProvider)) {
      return;
    }
    String result;
    try {
      await service.reportMaintenance(vehicle.id, note);
      result = 'Repair logged. Check Fleet in the portal for follow-up.';
    } catch (_) {
      result = 'Repair unconfirmed. Check Fleet before retrying.';
    }
    if (!context.mounted || service != ref.read(rideLiveServiceProvider)) {
      return;
    }
    ref.invalidate(rideFleetProvider);
    ScaffoldMessenger.of(context).showSnackBar(azMessage(result));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return ref
        .watch(rideFleetProvider)
        .when(
          loading: () => _spinner,
          error: (e, _) => _problem(
            'live-fleet-problem',
            rideLiveError(e, 'The fleet'),
            () => ref.invalidate(rideFleetProvider),
          ),
          data: (fleet) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (access.can('transit.trips.view') &&
                  access.can('transit.trips.manage')) ...[
                WorkButton(
                  key: const ValueKey('live-fleet-trips'),
                  label: 'Change a trip’s vehicle',
                  kind: WorkButtonKind.quiet,
                  onTap: () =>
                      context.push(AzRoutes.businessTrips(access.business.id)),
                ),
                const SizedBox(height: 12),
              ],
              if (fleet.isEmpty)
                _info('live-fleet-none', 'No vehicles are registered yet.'),
              for (final v in fleet) ...[
                _vehicle(v, colors),
                if (mayMaintain)
                  TextButton(
                    onPressed: () async {
                      final service = ref.read(rideLiveServiceProvider);
                      await showRepairJournal(context, service, v);
                      if (context.mounted) {
                        ref.invalidate(rideFleetProvider);
                      }
                    },
                    child: Text('Service history \u00b7 ${v.plate ?? v.name}'),
                  ),
                if (mayMaintain && v.needsMaintenance == false)
                  TextButton(
                    onPressed: () => _report(context, ref, v),
                    child: Text('Log repair \u00b7 ${v.plate ?? v.name}'),
                  ),
              ],
            ],
          ),
        );
  }

  Widget _vehicle(FleetVehicle v, AzamanColors colors) => _Card(
    key: ValueKey('live-vehicle-${v.id}'),
    colors: colors,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          v.name,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${v.plate ?? 'Plate —'} · ${_n(v.capacity)} seats · Driver ${v.driver ?? '—'}',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Text(
          [
            switch (v.active) {
              true => 'In service',
              false => 'Out of service',
              null => 'Status —',
            },
            if (v.needsMaintenance == true) 'maintenance open',
          ].join(', '),
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );
}
