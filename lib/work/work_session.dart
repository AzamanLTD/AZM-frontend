// =============================================================================
// WORK SESSION — clock-in, on shift, clock-out, and what the server confirmed
//
// The rule behind every line here: nothing shows as done before the server
// confirms it. A tap on Start shift moves to "clocking in" (the phone sent it);
// only the server's answer moves to "on shift". Time that counts for pay is the
// server's time, never this phone's clock. A clock-out that cannot reach the
// server is queued with the same idempotency key and says so plainly; the shift
// stays open until the server confirms it.
//
// Endpoints:
//   POST /business-os/employees/shifts/:shiftId/clock-in   exists (scheduled)
//   POST /business-os/employees/shifts/:shiftId/clock-out  exists (scheduled)
//   POST /business-os/employees/clock-in                   unscheduled
//   POST /business-os/employees/clock-out                  unscheduled
//
// Which shift to start: the workplaces list may name today's shift; the server
// does not send it today, so the member's own schedule is read instead
// (GET /business-os/employees/my-shifts, every workplace in one list) and the
// shift is matched to the workplace they picked. The same read settles a
// clock-in or clock-out whose answer was lost.
//
// The two unscheduled calls serve the owner's decision that staff may clock in
// with no scheduled shift (16 Dec 2026). A server that does not have them
// refuses, and the phone then says "not confirmed" and stays off shift. The
// same applies to the optional answer fields (`serverTime`, `summary`): when the
// server does not send one, the screen shows "—" rather than a guess.
// =============================================================================

import 'package:azaman/config.dart';
import 'package:azaman/work/team_unread.dart';
import 'package:azaman/work/work_ui.dart' show workHoursMinutes;
import 'package:azaman/services/workplace_headers.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

enum WorkPhase {
  /// Not on shift.
  off,

  /// Sent to the server, not yet confirmed. The phone is NOT clocked in.
  clockingIn,

  /// The server refused the clock-in; the reason is in [WorkSession.message].
  clockInRefused,

  /// Confirmed by the server.
  onShift,

  /// A clock-out is on its way and not yet confirmed.
  clockOutSending,

  /// A clock-out could not reach the server; it waits for the network.
  clockOutQueued,

  /// The server confirmed the clock-out; [WorkSession.summary] is set.
  ended,
}

/// The numbers a finished shift reports. Every value is nullable: a figure the
/// server did not send reads "—", never zero.
class WorkShiftSummary {
  const WorkShiftSummary({
    required this.clockedInAt,
    required this.clockedOutAt,
    this.rows = const [],
    this.heldDelivered,
  });

  final DateTime? clockedInAt;
  final DateTime? clockedOutAt;

  /// Label and value pairs the vertical reports (Tables served, Sales taken).
  /// A null value is unknown.
  final List<(String, String?)> rows;

  /// Held chats and notifications delivered at clock-out; null when unknown.
  final int? heldDelivered;

  Duration? get worked => (clockedInAt != null && clockedOutAt != null)
      ? clockedOutAt!.difference(clockedInAt!)
      : null;
}

class WorkSession {
  const WorkSession({
    this.phase = WorkPhase.off,
    this.workplace,
    this.shiftId,
    this.sentAt,
    this.confirmedAt,
    this.waitingForNetwork = false,
    this.message,
    this.queuedAt,
    this.lastConfirmed,
    this.summary,
  });

  final WorkPhase phase;
  final Workplace? workplace;
  final String? shiftId;

  /// Phone time of the last tap, shown as "Sent 08:02". Not used for pay.
  final DateTime? sentAt;

  /// The server's clock-in time. Null until the server confirms or says.
  final DateTime? confirmedAt;

  /// True while a request is waiting on a network that is not there.
  final bool waitingForNetwork;

  /// A refusal or failure in the server's own words.
  final String? message;

  /// Phone time a clock-out was queued.
  final DateTime? queuedAt;

  /// The last time the server confirmed anything for this shift.
  final DateTime? lastConfirmed;

  final WorkShiftSummary? summary;

  bool get isOnShift =>
      phase == WorkPhase.onShift ||
      phase == WorkPhase.clockOutSending ||
      phase == WorkPhase.clockOutQueued;

  WorkSession copyWith({
    WorkPhase? phase,
    Workplace? workplace,
    String? shiftId,
    DateTime? sentAt,
    DateTime? confirmedAt,
    bool? waitingForNetwork,
    String? message,
    bool clearMessage = false,
    DateTime? queuedAt,
    DateTime? lastConfirmed,
    WorkShiftSummary? summary,
  }) => WorkSession(
    phase: phase ?? this.phase,
    workplace: workplace ?? this.workplace,
    shiftId: shiftId ?? this.shiftId,
    sentAt: sentAt ?? this.sentAt,
    confirmedAt: confirmedAt ?? this.confirmedAt,
    waitingForNetwork: waitingForNetwork ?? this.waitingForNetwork,
    message: clearMessage ? null : (message ?? this.message),
    queuedAt: queuedAt ?? this.queuedAt,
    lastConfirmed: lastConfirmed ?? this.lastConfirmed,
    summary: summary ?? this.summary,
  );
}

// ── The member's own schedule ────────────────────────────────────────────────

/// An old clock-in timestamp survives clock-out. A dashboard refresh must
/// apply the same checks as the schedule before restoring an active job.
bool _openShift(Shift shift) =>
    (shift.status == ShiftStatus.clockedIn ||
        shift.status == ShiftStatus.late) &&
    shift.clockedInAt != null &&
    shift.clockedOutAt == null;

/// The member's shifts as the server lists them, for every workplace.
class WorkSchedule {
  const WorkSchedule({required this.known, this.shifts = const []});

  /// False when the server could not say, or sent a shift this app cannot
  /// read. Nothing may then claim that no shift is scheduled.
  final bool known;
  final List<Shift> shifts;

  static const unknown = WorkSchedule(known: false);

  /// The shift that can be started at [workplaceId] now: scheduled, not over,
  /// and either already begun or due later today. The earliest one wins.
  Shift? startableAt(String workplaceId, DateTime now) {
    final today = now.toLocal();
    Shift? best;
    for (final s in shifts) {
      if (s.businessProfileId != workplaceId) continue;
      if (s.status != ShiftStatus.scheduled || !s.endTime.isAfter(now)) {
        continue;
      }
      final start = s.startTime.toLocal();
      final dueToday =
          start.year == today.year &&
          start.month == today.month &&
          start.day == today.day;
      if (!dueToday && start.isAfter(today)) continue;
      if (best == null || s.startTime.isBefore(best.startTime)) best = s;
    }
    return best;
  }

  /// The shift the server already has open at [workplaceId].
  Shift? openAt(String workplaceId) {
    for (final s in shifts) {
      if (s.businessProfileId == workplaceId && _openShift(s)) {
        return s;
      }
    }
    return null;
  }

  /// The shift [id] once the server has closed it.
  Shift? closed(String? id) {
    for (final s in shifts) {
      if (s.id == id &&
          s.status == ShiftStatus.clockedOut &&
          s.clockedOutAt != null) {
        return s;
      }
    }
    return null;
  }
}

/// Reads the schedule. A server without the list (404) is
/// [WorkSchedule.unknown]; any other refusal is an [ApiException], and a dead
/// network throws as the client does.
Future<WorkSchedule> readWorkSchedule(ApiClient api) async {
  const unreadable = 'Your schedule could not be read. Try again.';
  final http.Response res;
  try {
    res = await api.get('/business-os/employees/my-shifts');
  } on ApiException catch (e) {
    if (e.statusCode == 404) return WorkSchedule.unknown;
    rethrow;
  }
  if (res.statusCode == 404) return WorkSchedule.unknown;
  Object? body;
  try {
    body = jsonDecode(res.body);
  } on FormatException {
    body = null;
  }
  if (res.statusCode != 200 ||
      body is! Map ||
      body['success'] != true ||
      body['shifts'] is! List) {
    throw ApiException(message: unreadable, statusCode: res.statusCode);
  }
  final rows = body['shifts'] as List;
  final shifts = rows.map(Shift.tryParse).nonNulls.toList();
  // The readable shifts can still be started, but with a row missing nothing
  // may claim that no shift is scheduled.
  return WorkSchedule(known: shifts.length == rows.length, shifts: shifts);
}

/// The schedule for display. A failed read is unknown, never "no shift".
final workScheduleProvider = FutureProvider.autoDispose<WorkSchedule>((
  ref,
) async {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  if (ref.state.hasValue) {
    ref.state = const AsyncData(WorkSchedule.unknown);
    ref.state = const AsyncLoading();
  }
  try {
    return await readWorkSchedule(ref.watch(apiClientProvider));
  } catch (_) {
    return WorkSchedule.unknown;
  }
});

/// How long the "clocking in" state stays up at least, so a fast answer does
/// not flash past before the member can read what happened.
const Duration kWorkMinPending = Duration(milliseconds: 900);

/// How often an unreachable request is tried again while the screen is open.
const Duration kWorkRetryEvery = Duration(seconds: 8);

class WorkSessionNotifier extends StateNotifier<WorkSession> {
  WorkSessionNotifier(this._ref, {Duration? minPending, Duration? retryEvery})
    : _minPending = minPending ?? kWorkMinPending,
      _retryEvery = retryEvery ?? kWorkRetryEvery,
      super(const WorkSession());

  final Ref _ref;
  final Duration _minPending;
  final Duration _retryEvery;
  static const _uuid = Uuid();

  String? _clockInKey;
  String? _clockOutKey;
  Timer? _retry;
  int _attempt = 0;

  @override
  void dispose() {
    _attempt++;
    _retry?.cancel();
    super.dispose();
  }

  // ── clock in ───────────────────────────────────────────────────────────────

  Future<void> clockIn(Workplace w) async {
    if (state.phase == WorkPhase.clockingIn || state.isOnShift) return;
    _clockInKey = _uuid.v4();
    final attempt = ++_attempt;
    state = WorkSession(
      phase: WorkPhase.clockingIn,
      workplace: w,
      shiftId: w.todayShift?.id,
      sentAt: DateTime.now(),
    );
    _ref.read(activeWorkplaceProvider.notifier).state = w.id;
    await _sendClockIn(attempt);
  }

  Future<void> _sendClockIn(int attempt) async {
    final w = state.workplace;
    if (w == null) return;
    final started = DateTime.now();
    var shiftId = state.shiftId;
    try {
      if (shiftId == null) {
        final schedule = await readWorkSchedule(_ref.read(apiClientProvider));
        if (attempt != _attempt) return;
        final open = schedule.openAt(w.id);
        if (open != null) {
          await _holdMinimum(started);
          if (attempt != _attempt) return;
          _adoptOpen(open);
          return;
        }
        shiftId = schedule.startableAt(w.id, DateTime.now())?.id;
        if (shiftId != null) state = state.copyWith(shiftId: shiftId);
      }
      final path = shiftId != null
          ? '/business-os/employees/shifts/$shiftId/clock-in'
          : '/business-os/employees/clock-in';
      final res = await _ref
          .read(apiClientProvider)
          .post(
            path,
            {'workplace': w.id},
            headers: workplaceHeaders(w.id),
            idempotencyKey: _clockInKey,
          );
      await _holdMinimum(started);
      if (attempt != _attempt) return; // cancelled, or a newer attempt
      final body = _shiftReply(res.statusCode, res.body);
      if (res.statusCode >= 400 || body['success'] == false) {
        await _refusedUnlessOpen(
          attempt,
          w,
          shiftId == null && res.statusCode == 404
              ? _noUnscheduled
              : body['message']?.toString(),
        );
        return;
      }
      final shift = _shiftOf(body);
      final server =
          DateTime.tryParse('${body['serverTime'] ?? ''}') ??
          shift?.clockedInAt;
      _retry?.cancel();
      state = state.copyWith(
        phase: WorkPhase.onShift,
        shiftId: shift?.id.isNotEmpty == true ? shift!.id : state.shiftId,
        confirmedAt: server,
        lastConfirmed: server,
        waitingForNetwork: false,
        clearMessage: true,
      );
      _refreshServerViews();
    } on ApiException catch (e) {
      await _holdMinimum(started);
      if (attempt != _attempt) return;
      await _refusedUnlessOpen(
        attempt,
        w,
        shiftId == null && e.statusCode == 404 ? _noUnscheduled : e.message,
      );
    } catch (_) {
      // No answer: the request may or may not have arrived. The same key goes
      // again, so the server cannot clock the member in twice.
      await _holdMinimum(started);
      if (attempt != _attempt) return;
      state = state.copyWith(waitingForNetwork: true);
      _retry?.cancel();
      _retry = Timer(_retryEvery, () {
        if (state.phase == WorkPhase.clockingIn && attempt == _attempt) {
          _sendClockIn(attempt);
        }
      });
    }
  }

  static const _noUnscheduled =
      'This workplace cannot start a shift that is not scheduled. Ask your '
      'manager to add you to the schedule.';

  /// The server's own record says this shift is open.
  void _adoptOpen(Shift open) {
    _retry?.cancel();
    state = state.copyWith(
      phase: WorkPhase.onShift,
      shiftId: open.id,
      confirmedAt: open.clockedInAt,
      lastConfirmed: open.clockedInAt,
      waitingForNetwork: false,
      clearMessage: true,
    );
    _refreshServerViews();
  }

  /// A refusal can follow a clock-in that did land but whose answer was lost
  /// ("Already clocked in."). The server's record decides, not the refusal.
  Future<void> _refusedUnlessOpen(int attempt, Workplace w, String? why) async {
    final open = (await _scheduleOrUnknown()).openAt(w.id);
    if (attempt != _attempt) return;
    if (open != null) {
      _adoptOpen(open);
    } else {
      _refused(why);
    }
  }

  Future<WorkSchedule> _scheduleOrUnknown() async {
    try {
      return await readWorkSchedule(_ref.read(apiClientProvider));
    } catch (_) {
      return WorkSchedule.unknown;
    }
  }

  void _refused(String? why) {
    _retry?.cancel();
    state = state.copyWith(
      phase: WorkPhase.clockInRefused,
      waitingForNetwork: false,
      message: (why == null || why.isEmpty)
          ? 'The server did not clock you in.'
          : why,
    );
  }

  /// Gives up waiting on the phone. If the server did record the clock-in
  /// meanwhile, the next read of today's shift shows it; nothing is assumed.
  void cancelClockIn() {
    if (state.phase != WorkPhase.clockingIn) return;
    _attempt++;
    _retry?.cancel();
    state = const WorkSession();
    _refreshServerViews();
  }

  /// Back to off after a refusal or after reading the summary.
  void dismiss() {
    _retry?.cancel();
    _attempt++;
    state = const WorkSession();
  }

  // ── clock out ──────────────────────────────────────────────────────────────

  Future<void> endShift({String? handOverTo}) async {
    if (state.phase == WorkPhase.clockOutSending) return;
    if (state.phase != WorkPhase.onShift &&
        state.phase != WorkPhase.clockOutQueued) {
      return;
    }
    _clockOutKey ??= _uuid.v4();
    state = state.copyWith(
      phase: WorkPhase.clockOutSending,
      sentAt: DateTime.now(),
      clearMessage: true,
    );
    await _sendClockOut(handOverTo);
  }

  String? _handOver;

  Future<void> _sendClockOut(String? handOverTo) async {
    final attempt = ++_attempt;
    _handOver = handOverTo ?? _handOver;
    final shiftId = state.shiftId;
    final path = shiftId != null
        ? '/business-os/employees/shifts/$shiftId/clock-out'
        : '/business-os/employees/clock-out';
    final started = DateTime.now();
    try {
      final res = await _ref
          .read(apiClientProvider)
          .post(
            path,
            {
              if (state.workplace != null) 'workplace': state.workplace!.id,
              if (_handOver != null) 'handOverTo': _handOver,
            },
            headers: workplaceHeaders(state.workplace?.id),
            idempotencyKey: _clockOutKey,
          );
      await _holdMinimum(started);
      if (attempt != _attempt) return;
      final body = _shiftReply(res.statusCode, res.body);
      if (res.statusCode >= 400 || body['success'] == false) {
        await _openUnlessClosed(
          attempt,
          body['message']?.toString() ?? 'The server did not end it.',
        );
        return;
      }
      _ended(body, _shiftOf(body));
    } on ApiException catch (e) {
      await _holdMinimum(started);
      if (attempt != _attempt) return;
      await _openUnlessClosed(attempt, e.message);
    } catch (_) {
      await _holdMinimum(started);
      if (attempt != _attempt) return;
      state = state.copyWith(
        phase: WorkPhase.clockOutQueued,
        queuedAt: state.queuedAt ?? DateTime.now(),
      );
      _retry?.cancel();
      _retry = Timer(_retryEvery, () {
        if (state.phase == WorkPhase.clockOutQueued) {
          endShift();
        }
      });
    }
  }

  void _ended(Map<String, dynamic> body, Shift? shift) {
    _retry?.cancel();
    final out =
        DateTime.tryParse('${body['serverTime'] ?? ''}') ?? shift?.clockedOutAt;
    state = state.copyWith(
      phase: WorkPhase.ended,
      lastConfirmed: out,
      summary: _summaryFrom(body, shift, out),
      clearMessage: true,
    );
    _clockInKey = null;
    _clockOutKey = null;
    _handOver = null;
    _refreshServerViews();
  }

  /// A refused clock-out leaves the shift open, unless the server's record
  /// shows it closed: an earlier send landed and its answer was lost.
  Future<void> _openUnlessClosed(int attempt, String why) async {
    final schedule = await _scheduleOrUnknown();
    if (attempt != _attempt) return;
    final closed = schedule.closed(state.shiftId);
    if (closed != null) {
      _ended(const {}, closed);
    } else {
      state = state.copyWith(phase: WorkPhase.onShift, message: why);
    }
  }

  /// The shift in an answer. Clock-in sends it as `shift`; clock-out wraps it
  /// once more, beside the worked hours.
  Shift? _shiftOf(Map<String, dynamic> body) {
    var raw = body['shift'];
    if (raw is Map && raw['shift'] is Map) raw = raw['shift'];
    return raw is Map ? Shift.fromJson(raw.cast<String, dynamic>()) : null;
  }

  WorkShiftSummary _summaryFrom(
    Map<String, dynamic> body,
    Shift? shift,
    DateTime? out,
  ) {
    final raw = body['summary'];
    final rows = <(String, String?)>[];
    int? held;
    // Both clock-out routes return net hours beside the nested shift.
    // The timestamps above the summary show elapsed time, including breaks.
    final receipt = body['shift'];
    final hours = receipt is Map ? receipt['workedHours'] : null;
    if (hours is num && hours.isFinite && hours >= 0 && (hours * 60).isFinite) {
      rows.add((
        'Time after breaks',
        workHoursMinutes(Duration(minutes: (hours * 60).round())),
      ));
    }
    if (raw is Map) {
      final list = raw['rows'];
      if (list is List) {
        for (final r in list) {
          if (r is Map) {
            rows.add((r['label'].toString(), r['value']?.toString()));
          }
        }
      }
      if (raw['heldDelivered'] is num) {
        held = (raw['heldDelivered'] as num).toInt();
      }
    }
    return WorkShiftSummary(
      clockedInAt: shift?.clockedInAt ?? state.confirmedAt,
      clockedOutAt: out,
      rows: rows,
      heldDelivered: held,
    );
  }

  // ── server truth ───────────────────────────────────────────────────────────

  /// Called when the dashboard reads a shift that is clocked in: the server
  /// says the member is on shift, whatever this phone remembers (a restart, a
  /// clock-in from another device).
  void hydrate(Workplace? w, Shift? current, {BusinessEmployee? employee}) {
    if (current == null ||
        w == null ||
        current.id.trim().isEmpty ||
        state.phase != WorkPhase.off ||
        !_openShift(current)) {
      return;
    }
    bool matchesJob(String id) =>
        id.isEmpty || id == w.id || (AppConfig.demoMode && id == 'biz-${w.id}');
    if (!matchesJob(current.businessProfileId)) return;
    // A rehire can have the same business and user but a new employee ID.
    if (employee != null &&
        (!matchesJob(employee.businessProfileId) ||
            (employee.id.isNotEmpty &&
                current.employeeId.isNotEmpty &&
                employee.id != current.employeeId))) {
      return;
    }
    state = WorkSession(
      phase: WorkPhase.onShift,
      workplace: w,
      shiftId: current.id,
      confirmedAt: current.clockedInAt,
      lastConfirmed: current.clockedInAt,
    );
  }

  void _refreshServerViews() {
    _ref.invalidate(workUnreadProvider);
    _ref.invalidate(workerDashboardProvider);
    _ref.invalidate(myShiftsProvider);
    _ref.invalidate(workScheduleProvider);
    _ref.invalidate(myWorkplacesProvider);
  }

  Future<void> _holdMinimum(DateTime started) async {
    final spent = DateTime.now().difference(started);
    if (spent < _minPending) await Future<void>.delayed(_minPending - spent);
  }

  Map<String, dynamic> _shiftReply(int status, String raw) {
    final body = _decode(raw);
    // Retry an ambiguous result with the original idempotency key.
    if (status < 400 && (status >= 300 || body['success'] is! bool)) {
      throw const FormatException('Missing shift acknowledgement');
    }
    return body;
  }

  Map<String, dynamic> _decode(String raw) {
    try {
      final d = jsonDecode(raw);
      return d is Map<String, dynamic> ? d : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }
}

final workSessionProvider =
    StateNotifierProvider<WorkSessionNotifier, WorkSession>((ref) {
      // A shift and its pending retries belong to one member, even if the
      // next member happens to work at the same business.
      ref.watch(authProvider.select((auth) => auth.user?.id));
      return WorkSessionNotifier(ref);
    });

// ── Open items, today's numbers ──────────────────────────────────────────────

/// A thing still open at the end of a shift (an unpaid bill, an unserved
/// ticket), and who could take it over.
class WorkOpenItems {
  const WorkOpenItems({
    required this.known,
    this.items = const [],
    this.handOver = const [],
    this.checked = const [],
  });

  /// False when the server could not say. The sheet then states that, and does
  /// not claim nothing is open.
  final bool known;
  final List<String> items;
  final List<WorkHandOver> handOver;
  final List<String> checked;

  static const unknown = WorkOpenItems(known: false);
}

class WorkHandOver {
  const WorkHandOver({required this.id, required this.name, this.until});
  final String id;
  final String name;
  final String? until;
}

/// Today and the exit sheet take independent snapshots but share one update
/// listener while the same job and shift are open. A socket event carries no
/// authority to update a count. Discard in-flight reads immediately and fetch
/// fresh figures once per short burst, including after a reconnect.
class _DutyRevision {
  bool stale = false;
}

class _DutyUpdates extends StateNotifier<_DutyRevision> {
  _DutyUpdates(String business, String kind) : super(_DutyRevision()) {
    final socket = SocketService.instance;
    _updates = socket.dutyUpdates.listen((event) {
      if (event.business == business && event.kind == kind) _changed();
    });
    _connections = socket.connections.listen((_) => _changed());
  }

  late final StreamSubscription<({String business, String kind})> _updates;
  late final StreamSubscription<void> _connections;
  Timer? _refresh;

  void _changed() {
    if (!mounted || state.stale) return;
    state.stale = true;
    _refresh = Timer(const Duration(milliseconds: 200), () {
      if (mounted) state = _DutyRevision();
    });
  }

  @override
  void dispose() {
    state.stale = true;
    _refresh?.cancel();
    unawaited(_updates.cancel());
    unawaited(_connections.cancel());
    super.dispose();
  }
}

final _dutyRevisionProvider = StateNotifierProvider.autoDispose
    .family<
      _DutyUpdates,
      _DutyRevision,
      ({String business, String shift, String kind})
    >((ref, key) => _DutyUpdates(key.business, key.kind));

// The end-shift sheet requests a fresh snapshot even when Today is mounted.
// A missing, stale or malformed reply cannot clear a worker's duties.
Future<Map<String, dynamic>?> _shiftBrief(Ref ref) async {
  final session = ref.watch(workSessionProvider);
  final id = session.workplace?.id;
  final shift = session.shiftId;
  final selected = ref.watch(activeWorkplaceProvider);
  if (!session.isOnShift ||
      id == null ||
      id.isEmpty ||
      shift == null ||
      shift.isEmpty ||
      (selected != null && selected != id)) {
    return null;
  }
  final kind = switch (session.workplace?.vertical.toLowerCase()) {
    'stay' => 'ROOM',
    'shop' => 'STOCK',
    _ => null,
  };
  final revision = kind == null
      ? null
      : ref.watch(
          _dutyRevisionProvider((business: id, shift: shift, kind: kind)),
        );
  if (revision?.stale == true) return null;
  try {
    final response = await ref
        .read(apiClientProvider)
        .get(
          '/business-os/employees/work/brief?shiftId=${Uri.encodeQueryComponent(shift)}',
          headers: workplaceHeaders(id),
        );
    if (revision?.stale == true || response.statusCode != 200) return null;
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (body['success'] != true ||
        body['businessProfileId'] != id ||
        body['shiftId'] != shift) {
      return null;
    }
    return body;
  } catch (_) {
    return null;
  }
}

final workOpenItemsProvider = FutureProvider.autoDispose<WorkOpenItems>((
  ref,
) async {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  if (ref.state.hasValue) {
    ref.state = const AsyncData(WorkOpenItems.unknown);
    ref.state = const AsyncLoading();
  }
  if (!AppConfig.demoMode) {
    final body = await _shiftBrief(ref);
    final checked = body?['checked'];
    final items = body?['items'];
    if (checked is! List ||
        checked.isEmpty ||
        checked.any((v) => v is! String || v.trim().isEmpty) ||
        items is! List ||
        items.any(
          (v) =>
              v is! Map ||
              v['text'] is! String ||
              (v['text'] as String).trim().isEmpty,
        )) {
      return WorkOpenItems.unknown;
    }
    return WorkOpenItems(
      known: true,
      checked: checked.cast<String>(),
      items: [for (final item in items) item['text'] as String],
    );
  }
  final id = ref.watch(activeWorkplaceProvider);
  try {
    final res = await ref
        .read(apiClientProvider)
        .get(
          '/business-os/employees/work/open-items'
          '${id == null ? '' : '?workplace=${Uri.encodeQueryComponent(id)}'}',
          headers: workplaceHeaders(id),
        );
    if (res.statusCode != 200) return WorkOpenItems.unknown;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return WorkOpenItems(
      known: true,
      items: [
        for (final i in (body['items'] as List? ?? const []))
          if (i is Map) i['text'].toString(),
      ],
      handOver: [
        for (final h in (body['handOver'] as List? ?? const []))
          if (h is Map)
            WorkHandOver(
              id: h['id'].toString(),
              name: h['name'].toString(),
              until: h['until']?.toString(),
            ),
      ],
    );
  } catch (_) {
    return WorkOpenItems.unknown;
  }
});

/// What the Today tab shows beyond the shift itself. Each part is optional:
/// the server may know none of it, and the tab then shows "—" or leaves the
/// card out.
class WorkToday {
  const WorkToday({
    this.metrics = const [],
    this.announcement,
    this.target,
    this.known = true,
    this.scheduleLink,
  });

  /// A failed read cannot be mistaken for a shift with no work.
  final bool known;

  /// Only the scoped, machine-readable brief can link to the personal roster.
  final ({String business, String shift})? scheduleLink;

  /// Label and value pairs; a null value is unknown ("—").
  final List<(String, String?)> metrics;
  final WorkAnnouncement? announcement;
  final WorkTarget? target;

  static const none = WorkToday(known: false);
}

class WorkAnnouncement {
  const WorkAnnouncement({
    required this.by,
    required this.role,
    required this.text,
  });
  final String by;
  final String role;
  final String text;
}

class WorkTarget {
  const WorkTarget({required this.label, required this.done, required this.of});
  final String label;
  final int done;
  final int of;
}

/// Today uses the same personal scope as the end-shift review.
final workTodayProvider = FutureProvider.autoDispose<WorkToday>((ref) async {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  if (ref.state.hasValue) {
    ref.state = const AsyncData(WorkToday.none);
    ref.state = const AsyncLoading();
  }
  if (!AppConfig.demoMode) {
    final body = await _shiftBrief(ref);
    if (body == null || body['metrics'] is! List) return WorkToday.none;
    final metrics = <(String, String?)>[];
    var reviewShifts = false;
    for (final row in body['metrics'] as List) {
      if (row is! Map) return WorkToday.none;
      final label = row['label'];
      if (label is! String || label.trim().isEmpty) return WorkToday.none;
      final count = row['value'];
      final value = count is int && count >= 0 ? count : null;
      metrics.add((label.trim(), value?.toString()));
      if (value != null &&
          value > 0 &&
          (row['source'] == 'COVER_REQUESTS' ||
              row['source'] == 'LATER_TODAY')) {
        reviewShifts = true;
      }
    }
    return WorkToday(
      metrics: metrics,
      scheduleLink: reviewShifts
          ? (
              business: body['businessProfileId'] as String,
              shift: body['shiftId'] as String,
            )
          : null,
    );
  }
  final id = ref.watch(activeWorkplaceProvider);
  try {
    final res = await ref
        .read(apiClientProvider)
        .get(
          '/business-os/employees/work/today'
          '${id == null ? '' : '?workplace=${Uri.encodeQueryComponent(id)}'}',
          headers: workplaceHeaders(id),
        );
    if (res.statusCode != 200) return WorkToday.none;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final a = body['announcement'];
    final t = body['target'];
    return WorkToday(
      metrics: [
        for (final m in (body['metrics'] as List? ?? const []))
          if (m is Map) (m['label'].toString(), m['value']?.toString()),
      ],
      announcement: a is Map
          ? WorkAnnouncement(
              by: a['by'].toString(),
              role: a['role'].toString(),
              text: a['text'].toString(),
            )
          : null,
      target: t is Map
          ? WorkTarget(
              label: t['label'].toString(),
              done: (t['done'] as num).toInt(),
              of: (t['of'] as num).toInt(),
            )
          : null,
    );
  } catch (_) {
    return WorkToday.none;
  }
});
