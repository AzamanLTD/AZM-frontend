// =============================================================================
// RIDE CREW: the conductor's day, online or not.
//
//   • Today's trips and their passengers are downloaded and kept on the
//     phone. Without a signal the last copy is shown, with when it was taken.
//   • A status tap (boarding, delayed, departed, arrived) or a scanned pass
//     changes the phone's copy at once and joins a queue kept on the phone.
//     The queue is sent in order whenever there is a connection (on opening,
//     after each tap, when the signal comes back, or on "Send now").
//   • A scanned pass is checked against the downloaded list before anything
//     is sent: the right trip, a passenger on it, not boarded, not expired.
//     The signature is the server's to check; a pass the server refuses later
//     is taken off "boarded" and the conductor is told whom to check again.
//   • A ticket sold at the counter (AZT1) boards only with a signal: this
//     trip's list is read again from the server, for the workplace in use, and
//     the ticket is sent only when it is on that list. Its code is a bearer
//     secret, so it never joins the queue or the phone's copy.
//   • What the server refuses is never retried: a tap that no longer fits
//     (the coach already left) is dropped with a note; a pass already used
//     counts as boarded. What never reached the server stays queued.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/ride_crew_service.dart';
import 'package:azaman/utils/checkin_scan.dart';

/// Where the phone keeps the day's trips and the queue.
abstract class RideCrewStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class PrefsRideCrewStore implements RideCrewStore {
  const PrefsRideCrewStore({this.account, this.workplace});
  final String? account;
  final String? workplace;

  // Never replay the old shared queue. It has no trustworthy owner or employer.
  String? _scoped(String key) {
    if (account == null ||
        account!.trim().isEmpty ||
        workplace == null ||
        workplace!.trim().isEmpty) {
      return null;
    }
    return 'ride_v2/${Uri.encodeComponent(account!)}/${Uri.encodeComponent(workplace!)}/$key';
  }

  @override
  Future<String?> read(String key) async {
    try {
      final scoped = _scoped(key);
      if (scoped == null) return null;
      return (await SharedPreferences.getInstance()).getString(scoped);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      final scoped = _scoped(key);
      if (scoped == null) return;
      await (await SharedPreferences.getInstance()).setString(scoped, value);
    } catch (_) {
      // The phone's copy is a convenience; the server is the record.
    }
  }
}

const _queueKey = 'ride_crew_queue';
String _tripsKey(DateTime day) => 'ride_crew_trips_${rideDayKey(day)}';

/// The next steps a trip may take, as the server orders them.
const crewTapsFrom = <String, List<String>>{
  'BOARDING': ['SCHEDULED', 'ACTIVE', 'DELAYED'],
  'DEPARTED': ['SCHEDULED', 'ACTIVE', 'DELAYED', 'BOARDING'],
  'DELAYED': ['SCHEDULED', 'ACTIVE', 'DELAYED', 'BOARDING', 'DEPARTED'],
  'ARRIVED': ['DEPARTED'],
};
List<String> crewNextSteps(String status) => [
  for (final e in ['BOARDING', 'DEPARTED', 'ARRIVED'])
    if (crewTapsFrom[e]!.contains(status)) e,
];
bool crewMayDelay(String status) => crewTapsFrom['DELAYED']!.contains(status);

class RideCrewState {
  final List<CrewTrip> trips;
  final List<CrewTap> queue;
  final bool loading;
  final bool syncing;

  /// The last attempt to reach the server failed.
  final bool offline;

  /// When the trip list was last downloaded.
  final DateTime? downloadedAt;
  final String? loadError;

  /// What the conductor should know: refusals, dropped taps, told counts.
  final List<String> notes;

  const RideCrewState({
    this.trips = const [],
    this.queue = const [],
    this.loading = false,
    this.syncing = false,
    this.offline = false,
    this.downloadedAt,
    this.loadError,
    this.notes = const [],
  });

  CrewTrip? trip(String id) => trips.where((t) => t.id == id).firstOrNull;

  RideCrewState copyWith({
    List<CrewTrip>? trips,
    List<CrewTap>? queue,
    bool? loading,
    bool? syncing,
    bool? offline,
    DateTime? downloadedAt,
    String? loadError,
    bool clearLoadError = false,
    List<String>? notes,
  }) => RideCrewState(
    trips: trips ?? this.trips,
    queue: queue ?? this.queue,
    loading: loading ?? this.loading,
    syncing: syncing ?? this.syncing,
    offline: offline ?? this.offline,
    downloadedAt: downloadedAt ?? this.downloadedAt,
    loadError: clearLoadError ? null : (loadError ?? this.loadError),
    notes: notes ?? this.notes,
  );
}

/// What a scan came to, for the conductor.
class CrewScanOutcome {
  final bool boarded;
  final String message;
  final CrewPassenger? passenger;
  const CrewScanOutcome(this.boarded, this.message, {this.passenger});
  bool get pending => boarded && passenger?.boardedHere == true;

  factory CrewScanOutcome.afterScan(CrewPassenger? current) {
    if (current == null || !current.boarded) {
      return CrewScanOutcome(
        false,
        'Boarding was not accepted. Check the passenger list.',
        passenger: current,
      );
    }
    return CrewScanOutcome(
      true,
      current.boardedHere
          ? 'Awaiting confirmation for ${current.seatText}'
          : 'Boarded: ${current.seatText}',
      passenger: current,
    );
  }
}

class RideCrewController extends StateNotifier<RideCrewState> {
  RideCrewController(
    this._svc, {
    RideCrewStore store = const PrefsRideCrewStore(),
    DateTime Function()? now,
  }) : _store = store,
       _now = now ?? DateTime.now,
       super(const RideCrewState());

  final RideCrewService _svc;
  final RideCrewStore _store;
  final DateTime Function() _now;

  DateTime get _today {
    final n = _now();
    return DateTime(n.year, n.month, n.day);
  }

  Future<void> _saveTrips() => _store.write(
    _tripsKey(_today),
    jsonEncode({
      'downloadedAt': state.downloadedAt?.toUtc().toIso8601String(),
      'trips': [for (final t in state.trips) t.toJson()],
    }),
  );

  Future<void> _saveQueue() => _store.write(
    _queueKey,
    jsonEncode([for (final q in state.queue) q.toJson()]),
  );

  void _note(String text) {
    final notes = [...state.notes, text];
    state = state.copyWith(
      notes: notes.length > 20 ? notes.sublist(notes.length - 20) : notes,
    );
  }

  void dismissNotes() => state = state.copyWith(notes: const []);

  Future<void> reconnect() async {
    if (mounted && (state.queue.isNotEmpty || state.offline)) await load();
  }

  /// Today's trips: the phone's copy at once, then the server's, then the
  /// queue is sent.
  Future<void> load() async {
    if (!mounted || state.loading || state.syncing) return;
    state = state.copyWith(loading: true, clearLoadError: true);
    final cached = await _store.read(_tripsKey(_today));
    final queued = await _store.read(_queueKey);
    if (!mounted) return;
    var trips = state.trips;
    DateTime? downloadedAt = state.downloadedAt;
    if (cached != null && trips.isEmpty) {
      try {
        final j = jsonDecode(cached) as Map<String, dynamic>;
        trips = [
          for (final t in (j['trips'] as List? ?? const []))
            if (t is Map<String, dynamic>) CrewTrip.fromManifest(t),
        ];
        downloadedAt = DateTime.tryParse('${j['downloadedAt']}')?.toLocal();
      } catch (_) {
        // A broken copy is no copy.
      }
    }
    var queue = state.queue;
    if (queued != null && queue.isEmpty) {
      try {
        queue = [
          for (final q in (jsonDecode(queued) as List))
            if (q is Map<String, dynamic>) CrewTap.fromJson(q),
        ];
      } catch (_) {}
    }
    state = state.copyWith(
      // A restart can interrupt the two writes in _enqueue. Recover the
      // pending scan before the cached list can accept the same pass again.
      trips: _withQueue(trips, queue),
      queue: queue,
      downloadedAt: downloadedAt,
    );

    try {
      final fresh = await _svc.today(_today);
      if (!mounted) return;
      // A lost response or a shift change may leave an already confirmed
      // pass on this phone. Only the fresh manifest can retire that scan.
      final confirmed = {
        for (final trip in fresh)
          for (final passenger in trip.passengers)
            if (passenger.boarded && !passenger.boardedHere)
              (trip.id, passenger.bookingId),
      };
      final pending = [
        for (final tap in state.queue)
          if (tap.kind != 'board' ||
              !confirmed.contains((tap.tripId, tap.bookingId)))
            tap,
      ];
      final reconciled = pending.length != state.queue.length;
      state = state.copyWith(
        trips: _withQueue(fresh, pending),
        queue: pending,
        downloadedAt: _now(),
        offline: false,
        loading: false,
      );
      if (reconciled) await _saveQueue();
      if (!mounted) return;
      await _saveTrips();
    } on RideCrewUnreachable {
      if (!mounted) return;
      state = state.copyWith(offline: true, loading: false);
    } on RideCrewRefused catch (e) {
      if (!mounted) return;
      state = RideCrewState(loadError: e.message);
      await _saveTrips();
      return;
    }
    await flush();
  }

  /// The server's trips with what this phone has done and not yet sent.
  List<CrewTrip> _withQueue(List<CrewTrip> trips, List<CrewTap> queue) {
    var out = trips;
    for (final q in queue) {
      out = [
        for (final t in out)
          if (t.id != q.tripId)
            t
          else if (q.kind == 'status')
            t.copyWith(status: _statusAfter(t.status, q.status!))
          else
            t.copyWith(
              passengers: [
                for (final p in t.passengers)
                  p.bookingId == q.bookingId && p.waiting
                      ? p.copyWith(boardedHere: true)
                      : p,
              ],
            ),
      ];
    }
    return out;
  }

  String _statusAfter(String current, String event) {
    if (!(crewTapsFrom[event]?.contains(current) ?? false)) return current;
    if (event != 'DELAYED') return event;
    // Late while boarding stays boarding; late on the road stays on the road.
    return current == 'BOARDING' || current == 'DEPARTED' ? current : 'DELAYED';
  }

  Future<void> _enqueue(CrewTap tap) async {
    state = state.copyWith(
      queue: [...state.queue, tap],
      trips: _withQueue(state.trips, [tap]),
    );
    await _saveQueue();
    if (mounted) await _saveTrips();
  }

  /// A status tap. Returns null when queued, or why it cannot be done.
  Future<String?> tap(
    String tripId,
    String status, {
    int? minutes,
    String? reason,
  }) async {
    final trip = state.trip(tripId);
    if (trip == null) return 'This trip is not on today\'s list.';
    if (!(crewTapsFrom[status]?.contains(trip.status) ?? false)) {
      return 'This trip is ${trip.status.toLowerCase()}: it cannot be marked ${status.toLowerCase()} now.';
    }
    if (status == 'DELAYED') {
      if (minutes == null || minutes < 1 || minutes > 720) {
        return 'Say how many minutes late, from 1 to 720.';
      }
      if (reason == null || reason.trim().isEmpty) {
        return 'Say why: every passenger reads it.';
      }
    }
    await _enqueue(
      CrewTap.status(
        tripId: tripId,
        status: status,
        at: _now(),
        minutes: minutes,
        reason: reason?.trim(),
      ),
    );
    await flush();
    return null;
  }

  /// A scanned code, checked against today's list before anything is sent.
  Future<CrewScanOutcome> scan(String raw, {String? onTripId}) async {
    if (isCounterTicket(raw)) return _boardCounterTicket(raw, onTripId);
    final parsed = parseCheckInScan(raw);
    if (parsed.kind != CheckInScanKind.transit) {
      return const CrewScanOutcome(false, 'This is not a boarding pass.');
    }
    final pass = readBoardingPass(parsed.token);
    if (pass == null) {
      return const CrewScanOutcome(false, 'This pass cannot be read.');
    }
    final trip = state.trip(pass.tripId);
    if (trip == null || (onTripId != null && onTripId != trip.id)) {
      return const CrewScanOutcome(
        false,
        'This pass is for another trip. Check the time and the route on it.',
      );
    }
    final p = trip.passengers.where((x) => x.bookingId == pass.bookingId);
    if (p.isEmpty) {
      return const CrewScanOutcome(
        false,
        'Not on this trip\'s list. Send them to the counter.',
      );
    }
    final passenger = p.first;
    if (passenger.boarded) {
      return CrewScanOutcome(
        false,
        'Already boarded: ${passenger.seatText}.',
        passenger: passenger,
      );
    }
    if (passenger.status != 'CONFIRMED') {
      return CrewScanOutcome(
        false,
        'This booking is ${passenger.status.toLowerCase().replaceAll('_', ' ')}.',
        passenger: passenger,
      );
    }
    if (pass.expiresAt != null && pass.expiresAt!.isBefore(_now())) {
      return CrewScanOutcome(
        false,
        'This pass has expired. Ask them to open their pass again.',
        passenger: passenger,
      );
    }
    await _enqueue(
      CrewTap.board(
        tripId: trip.id,
        bookingId: passenger.bookingId,
        token: parsed.token,
        at: _now(),
      ),
    );
    await flush();
    if (!mounted) return const CrewScanOutcome(false, 'Workplace changed.');
    return CrewScanOutcome.afterScan(
      state
          .trip(trip.id)
          ?.passengers
          .where((p) => p.bookingId == passenger.bookingId)
          .firstOrNull,
    );
  }

  /// A counter ticket: checked against this trip's list as the server has it
  /// now, then sent once. Nothing is queued or tried again by itself.
  Future<CrewScanOutcome> _boardCounterTicket(
    String raw,
    String? tripId,
  ) async {
    const changed = CrewScanOutcome(false, 'Workplace changed.');
    final ticket = readCounterTicket(raw);
    if (ticket == null) {
      return const CrewScanOutcome(
        false,
        'This counter ticket cannot be read. Nobody was boarded.',
      );
    }
    if (tripId == null || state.trip(tripId) == null) {
      return const CrewScanOutcome(
        false,
        'Open the trip first, then scan the counter ticket.',
      );
    }
    try {
      final fresh = await _svc.trip(tripId);
      if (!mounted) return changed;
      final trip = _withQueue([fresh], state.queue).single;
      state = state.copyWith(
        offline: false,
        trips: [for (final t in state.trips) t.id == tripId ? trip : t],
      );
      await _saveTrips();
    } on RideCrewUnreachable {
      if (!mounted) return changed;
      state = state.copyWith(offline: true);
      return const CrewScanOutcome(
        false,
        'The server could not be reached, and a counter ticket needs a signal. Nobody was boarded. Scan it again when you are connected.',
      );
    } on RideCrewRefused catch (e) {
      if (!mounted) return changed;
      return CrewScanOutcome(false, '${e.message} Nobody was boarded.');
    }
    if (!mounted) return changed;

    CrewPassenger? find() => state
        .trip(tripId)
        ?.passengers
        .where((p) => p.bookingRef.toUpperCase() == ticket.bookingRef)
        .firstOrNull;
    final passenger = find();
    if (passenger == null) {
      return const CrewScanOutcome(
        false,
        'This ticket is not on this trip\'s list. Nobody was boarded.',
      );
    }
    if (passenger.boarded) {
      return CrewScanOutcome(
        false,
        passenger.boardedHere
            ? 'Already scanned on this phone, not confirmed yet: ${passenger.seatText}.'
            : 'Already boarded: ${passenger.seatText}.',
        passenger: passenger,
      );
    }
    if (passenger.status != 'CONFIRMED') {
      return CrewScanOutcome(
        false,
        'This booking is ${passenger.status.toLowerCase().replaceAll('_', ' ')}.',
        passenger: passenger,
      );
    }

    void markBoarded() => _setPassenger(
      tripId,
      passenger.bookingId,
      (p) => p.copyWith(status: 'IN_PROGRESS', boardedHere: false),
    );
    try {
      await _svc.boardCounterTicket(
        bookingRef: ticket.bookingRef,
        code: ticket.code,
        bookingId: passenger.bookingId,
        tripId: tripId,
      );
      if (!mounted) return changed;
      markBoarded();
      await _saveTrips();
      if (!mounted) return changed;
      return CrewScanOutcome.afterScan(find());
    } on RideCrewUnreachable {
      return CrewScanOutcome(
        false,
        'No clear answer from the server. Scan the same ticket again: it cannot be boarded twice.',
        passenger: passenger,
      );
    } on RideCrewRefused catch (e) {
      if (!mounted) return changed;
      if (e.code == 'ALREADY_BOARDED') {
        markBoarded();
        await _saveTrips();
        return CrewScanOutcome(
          false,
          'Already boarded: ${passenger.seatText}.',
          passenger: passenger,
        );
      }
      return CrewScanOutcome(
        false,
        '${e.message} Nobody was boarded.',
        passenger: passenger,
      );
    }
  }

  /// Sends the queue in order. Stops at the first request that does not
  /// reach the server; what the server answers is never sent again.
  Future<void> flush() async {
    if (!mounted) return;
    if (state.loading || state.syncing || state.queue.isEmpty) {
      if (state.queue.isEmpty && state.offline && !state.loading) {
        // Nothing to send; whether we are offline is learnt on the next call.
      }
      return;
    }
    state = state.copyWith(syncing: true);
    var reached = true;
    while (state.queue.isNotEmpty) {
      final q = state.queue.first;
      try {
        if (q.kind == 'status') {
          final told = await _svc.status(q);
          if (!mounted) return;
          _note(
            told == null
                ? '${_label(q.status!)} sent. Passenger count unavailable.'
                : '${_label(q.status!)} sent · $told passenger${told == 1 ? '' : 's'} told',
          );
        } else {
          await _svc.board(q.token!, q.at);
          if (!mounted) return;
          _confirmBoarded(q);
        }
        _drop(q);
      } on RideCrewUnreachable {
        if (!mounted) return;
        reached = false;
        break;
      } on RideCrewRefused catch (e) {
        if (!mounted) return;
        _refused(q, e);
        _drop(q);
      }
      await _saveQueue();
      if (!mounted) return;
    }
    state = state.copyWith(syncing: false, offline: !reached);
    await _saveTrips();
  }

  void _drop(CrewTap q) => state = state.copyWith(
    queue: [
      for (final x in state.queue)
        if (x.eventId != q.eventId) x,
    ],
  );

  void _setPassenger(
    String tripId,
    String bookingId,
    CrewPassenger Function(CrewPassenger) f,
  ) {
    state = state.copyWith(
      trips: [
        for (final t in state.trips)
          t.id != tripId
              ? t
              : t.copyWith(
                  passengers: [
                    for (final p in t.passengers)
                      p.bookingId == bookingId ? f(p) : p,
                  ],
                ),
      ],
    );
  }

  void _confirmBoarded(CrewTap q) => _setPassenger(
    q.tripId,
    q.bookingId!,
    (p) => p.copyWith(status: 'IN_PROGRESS', boardedHere: false),
  );

  void _refused(CrewTap q, RideCrewRefused e) {
    if (q.kind == 'board') {
      if (e.code == 'QR_TOKEN_ALREADY_USED') {
        _confirmBoarded(q);
        return;
      }
      final p = state
          .trip(q.tripId)
          ?.passengers
          .where((x) => x.bookingId == q.bookingId)
          .firstOrNull;
      _setPassenger(
        q.tripId,
        q.bookingId!,
        (p) => p.copyWith(boardedHere: false),
      );
      final who = p == null
          ? 'A passenger'
          : '${p.name ?? p.bookingRef} (${p.seatText})';
      _note('$who was not boarded: ${e.message} Check them again.');
      return;
    }
    if (e.code == 'STATUS_NOT_ALLOWED') {
      _note('${_label(q.status!)} was not sent: ${e.message}');
    } else {
      _note('${_label(q.status!)} was refused: ${e.message}');
    }
  }

  static String _label(String status) => switch (status) {
    'BOARDING' => 'Boarding',
    'DELAYED' => 'Delay',
    'DEPARTED' => 'Departed',
    'ARRIVED' => 'Arrived',
    _ => status,
  };
}

final rideCrewProvider =
    StateNotifierProvider.autoDispose<RideCrewController, RideCrewState>((ref) {
      final account = ref.watch(
        authProvider.select((a) => a.isAuthenticated ? a.user?.azamanId : null),
      );
      final controller = RideCrewController(
        ref.watch(rideCrewServiceProvider),
        store: PrefsRideCrewStore(
          account: account,
          workplace: ref.watch(rideWorkplaceProvider),
        ),
      );
      // Recheck the manifest before replaying scans after a signal loss.
      ref.listen<AsyncValue<bool>>(connectivityProvider, (prev, next) {
        if (next.valueOrNull == true && prev?.valueOrNull != true) {
          controller.reconnect();
        }
      });
      return controller;
    }, dependencies: [rideCrewServiceProvider, rideWorkplaceProvider]);
