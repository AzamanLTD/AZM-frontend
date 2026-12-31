// lib/screens/worker/floor/floor_controller.dart
// =============================================================================
// The waiter's floor, kept current.
//
// The floor is read from the server (GET /api/dine-in/floor) when the screen
// opens, on pull-to-refresh, after every action (the server answers the table
// as it now is), and whenever the kitchen room says something changed
// (tickets, the pass, who has which table). Live events only trigger a read:
// the screen never draws a state the server has not sent. Without a socket
// the floor still refreshes every [fallbackRefresh].
// =============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/floor_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/eat/service_place.dart';

bool floorAccessDenied(Object? error) =>
    error is ApiException &&
    error is! SessionUnconfirmedException &&
    const {401, 403, 404, 410}.contains(error.statusCode);

/// A buzz the waiter should see: "T4: Jollof x2 ready".
class FloorBuzz {
  final String event;
  final String text;
  final String? tabId;
  const FloorBuzz(this.event, this.text, this.tabId);
}

class FloorController extends StateNotifier<AsyncValue<FloorSnapshot>> {
  FloorController(
    this._service,
    this._socket, {
    Duration? fallbackRefresh,
    this.branch,
  }) : super(const AsyncValue.loading()) {
    _socket.onFloorEvent(_onEvent);
    _socket.joinBusinessKitchen();
    _timer = Timer.periodic(
      fallbackRefresh ?? const Duration(seconds: 30),
      (_) => refresh(),
    );
    refresh();
  }

  final FloorService _service;

  /// Only this branch's tables, or every table.
  final String? branch;
  final SocketService _socket;
  Timer? _timer;
  Timer? _debounce;
  bool _loading = false;
  bool _again = false;
  // A read started before a confirmed change must not undo it on screen.
  int _revision = 0;

  // A notification can race a branch switch or a table reassignment.
  // Only display it after a read that began after the notification.
  final _pending = <String, FloorBuzz>{};
  final _buzzes = StreamController<FloorBuzz>.broadcast();

  /// The waiter's own buzzes, for a toast on screen.
  Stream<FloorBuzz> get buzzes => _buzzes.stream;

  Future<void> refresh() async {
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    final revision = _revision;
    final alerts = _pending.values.toList();
    _pending.clear();
    try {
      final snap = await _service.floor(locationId: branch);
      if (mounted && revision == _revision) {
        state = AsyncValue.data(snap);
        if (!mounted) return;
        for (final alert in alerts) {
          if (snap.byTab(alert.tabId!)?.mine == true &&
              !_pending.containsKey(alert.tabId)) {
            _buzzes.add(alert);
          }
        }
      }
    } catch (e, st) {
      // An outage can keep the last floor. A refusal withdraws it even if
      // a handoff completed while this read was in flight.
      if (mounted && (floorAccessDenied(e) || !state.hasValue)) {
        state = AsyncValue.error(e, st);
      }
    } finally {
      _loading = false;
      if (_again && mounted) {
        _again = false;
        unawaited(refresh());
      }
    }
  }

  /// Put the server's answer for one table on the floor at once.
  void applyTable(FloorTable table) {
    final snap = state.valueOrNull;
    if (snap == null || !mounted) return;
    _revision++;
    final tables = [
      for (final t in snap.tables) t.tabId == table.tabId ? table : t,
      if (snap.byTab(table.tabId) == null) table,
    ];
    state = AsyncValue.data(
      snap.withTables(
        tables,
        snap.freeTables.where((f) => f.id != table.tableId).toList(),
      ),
    );
    _soon();
  }

  /// A paid table is off the floor at once; the read after it says more.
  void takeOffFloor(String tabId) {
    final snap = state.valueOrNull;
    if (snap == null || !mounted) return;
    _revision++;
    state = AsyncValue.data(
      snap.withTables(
        snap.tables.where((t) => t.tabId != tabId).toList(),
        snap.freeTables,
      ),
    );
    _soon();
  }

  void _onEvent(String event, Map<String, dynamic> payload) {
    if (event == 'waiter_pass_ready' ||
        event == 'waiter_confirm_needed' ||
        event == 'waiter_bill_asked') {
      final text = payload['text'];
      final tab = payload['tabId']?.toString();
      if (text is String &&
          text.trim().isNotEmpty &&
          tab != null &&
          tab.isNotEmpty) {
        _pending.remove(tab);
        if (_pending.length >= 32) _pending.remove(_pending.keys.first);
        _pending[tab] = FloorBuzz(event, text, tab);
      }
    }
    _soon();
  }

  // Several events arrive together (a ticket, its tab, the pass): read once.
  void _soon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _debounce?.cancel();
    _socket.removeFloorEventListener(_onEvent);
    _socket.leaveBusinessKitchen();
    _buzzes.close();
    super.dispose();
  }
}

final floorControllerProvider =
    StateNotifierProvider.autoDispose<
      FloorController,
      AsyncValue<FloorSnapshot>
    >((ref) {
      ref.watch(authProvider.select((auth) => auth.user?.id));
      return FloorController(
        ref.watch(floorServiceProvider),
        ref.read(socketServiceProvider),
        branch: ref.watch(serviceBranchProvider),
      );
    });
