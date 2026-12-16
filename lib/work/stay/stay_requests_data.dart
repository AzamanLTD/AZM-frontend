// lib/work/stay/stay_requests_data.dart
// =============================================================================
// GUEST REQUESTS on a front desk or housekeeping phone (Work mode, Stay).
//
// PROPOSED, not in the backend: GET /business-os/hotel/guest-requests and the
// take, escalate, done and decision actions (see work_stay_handlers.dart for
// the contract). The backend has no guest request model at all. Against a real
// server the list answers 404 and the screen says the hotel's server does not
// do guest requests yet; nothing is invented.
//
// The server is the source of truth: a button shows a spinner, sends the call,
// then reads the list again and draws what the server says.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

class GuestRequest {
  const GuestRequest({
    required this.id,
    required this.kind,
    required this.title,
    required this.room,
    required this.status,
    this.guest,
    this.priority = 'NORMAL',
    this.askedAt,
    this.takenBy,
    this.extraCost,
    this.nextArrival,
    this.detail,
    this.decision,
    this.guestSeenAt,
  });

  final String id;

  /// HOUSEKEEPING, MAINTENANCE, LATE_CHECKOUT or FOOD.
  final String kind;
  final String title;
  final String room;
  final String? guest;

  /// NEW, IN_PROGRESS, ENGINEER_TOLD, NEEDS_APPROVAL, APPROVED or DECLINED.
  final String status;
  final String priority;
  final DateTime? askedAt;
  final String? takenBy;

  /// Cedis, exact two decimals, or null when the server gave none.
  final String? extraCost;
  final String? nextArrival;
  final String? detail;
  final String? decision;
  final DateTime? guestSeenAt;

  bool get urgent => priority == 'URGENT';
  bool get needsApproval => status == 'NEEDS_APPROVAL';
  bool get decided => status == 'APPROVED' || status == 'DECLINED';
  bool get isNew => status == 'NEW';
  bool get mine => takenBy == 'kofi';

  /// Minutes since asked, or null when the server did not say when.
  int? minutesAgo(DateTime now) =>
      askedAt == null ? null : now.difference(askedAt!).inMinutes;

  factory GuestRequest.fromJson(Map<String, dynamic> j) => GuestRequest(
    id: '${j['id']}',
    kind: '${j['kind'] ?? ''}',
    title: '${j['title'] ?? 'Request'}',
    room: '${j['room'] ?? '—'}',
    status: '${j['status'] ?? ''}',
    guest: j['guest']?.toString(),
    priority: '${j['priority'] ?? 'NORMAL'}',
    askedAt: DateTime.tryParse('${j['askedAt']}')?.toLocal(),
    takenBy: j['takenBy']?.toString(),
    extraCost: j['extraCost']?.toString(),
    nextArrival: j['nextArrival']?.toString(),
    detail: j['detail']?.toString(),
    decision: j['decision']?.toString(),
    guestSeenAt: DateTime.tryParse('${j['guestSeenAt']}')?.toLocal(),
  );
}

String stayErrorText(Object e) {
  if (e is ApiException) {
    if (e.statusCode == 404 && e.code == null) {
      return 'This hotel’s server does not do guest requests yet.';
    }
    final m = e.message.trim();
    return m.isEmpty ? 'The front desk refused that.' : m;
  }
  return 'Not reachable. Nothing changed.';
}

class GuestRequestService {
  GuestRequestService(this._api);
  final ApiClient _api;

  Future<List<GuestRequest>> list() async {
    final res = await _api.get('/business-os/hotel/guest-requests');
    final d = jsonDecode(res.body);
    final raw = d is Map ? d['requests'] : null;
    return [
      for (final r in (raw as List? ?? const []))
        if (r is Map) GuestRequest.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  Future<void> _post(String id, String action, [Map<String, dynamic>? body]) =>
      _api.post('/business-os/hotel/guest-requests/$id/$action', body ?? {});

  Future<void> take(String id) => _post(id, 'take');
  Future<void> escalate(String id) => _post(id, 'escalate');
  Future<void> done(String id) => _post(id, 'done');
  Future<void> decide(String id, bool approve) =>
      _post(id, 'decision', {'decision': approve ? 'APPROVE' : 'DECLINE'});
}

final guestRequestServiceProvider = Provider<GuestRequestService>(
  (ref) => GuestRequestService(ref.watch(apiClientProvider)),
);

class GuestRequestsState {
  const GuestRequestsState({
    this.requests = const AsyncValue.loading(),
    this.busy = const {},
    this.problems = const {},
  });
  final AsyncValue<List<GuestRequest>> requests;
  final Set<String> busy;
  final Map<String, String> problems;

  GuestRequestsState copyWith({
    AsyncValue<List<GuestRequest>>? requests,
    Set<String>? busy,
    Map<String, String>? problems,
  }) => GuestRequestsState(
    requests: requests ?? this.requests,
    busy: busy ?? this.busy,
    problems: problems ?? this.problems,
  );
}

class GuestRequests extends StateNotifier<GuestRequestsState> {
  GuestRequests(this._service, {Duration? every})
    : super(const GuestRequestsState()) {
    _timer = Timer.periodic(
      every ?? const Duration(seconds: 20),
      (_) => refresh(),
    );
    refresh();
  }

  final GuestRequestService _service;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final list = await _service.list();
      if (mounted) state = state.copyWith(requests: AsyncValue.data(list));
    } catch (e, st) {
      if (mounted && !state.requests.hasValue) {
        state = state.copyWith(requests: AsyncValue.error(e, st));
      }
    }
  }

  Future<void> _act(String id, Future<void> Function() call) async {
    state = state.copyWith(
      busy: {...state.busy, id},
      problems: {...state.problems}..remove(id),
    );
    try {
      await call();
      await refresh();
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          problems: {...state.problems, id: stayErrorText(e)},
        );
      }
      await refresh();
    } finally {
      if (mounted) state = state.copyWith(busy: {...state.busy}..remove(id));
    }
  }

  Future<void> take(GuestRequest r) => _act(r.id, () => _service.take(r.id));
  Future<void> escalate(GuestRequest r) =>
      _act(r.id, () => _service.escalate(r.id));
  Future<void> done(GuestRequest r) => _act(r.id, () => _service.done(r.id));
  Future<void> decide(GuestRequest r, bool approve) =>
      _act(r.id, () => _service.decide(r.id, approve));
}

final guestRequestsProvider =
    StateNotifierProvider.autoDispose<GuestRequests, GuestRequestsState>(
      (ref) => GuestRequests(ref.watch(guestRequestServiceProvider)),
    );
