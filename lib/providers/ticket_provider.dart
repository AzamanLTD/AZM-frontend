// =============================================================================
// TICKET PROVIDER — Phase UI-4 (2026-05-26)
//
// Riverpod state for the Tickets Engine. Two providers:
//
//   • ticketDashboardProvider(friendshipId)  — list of tickets per friendship,
//                                              filtered by status tab.
//   • ticketWorkspaceProvider(ticketId)      — single ticket detail + message
//                                              history with optimistic appends.
//
// Both providers absorb realtime socket events via the bridge methods
// (`onRealtimeTicketCreated`, `onRealtimeTicketStatusChanged`,
// `onRealtimeTicketMessage`) — call them from the unified socket listener
// (already in place in `socket_service.dart`) when the corresponding events
// arrive.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/ticket_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Dashboard (one notifier per friendship)
// ─────────────────────────────────────────────────────────────────────────────

class TicketDashboardState {
  final TicketStatus activeTab;
  final List<Ticket> openTickets;
  final List<Ticket> closedTickets;
  final List<Ticket> cancelledTickets;
  final bool isLoading;
  final String? error;

  const TicketDashboardState({
    this.activeTab = TicketStatus.open,
    this.openTickets = const [],
    this.closedTickets = const [],
    this.cancelledTickets = const [],
    this.isLoading = false,
    this.error,
  });

  TicketDashboardState copyWith({
    TicketStatus? activeTab,
    List<Ticket>? openTickets,
    List<Ticket>? closedTickets,
    List<Ticket>? cancelledTickets,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return TicketDashboardState(
      activeTab: activeTab ?? this.activeTab,
      openTickets: openTickets ?? this.openTickets,
      closedTickets: closedTickets ?? this.closedTickets,
      cancelledTickets: cancelledTickets ?? this.cancelledTickets,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }

  List<Ticket> ticketsFor(TicketStatus s) {
    switch (s) {
      case TicketStatus.open:
        return openTickets;
      case TicketStatus.closed:
        return closedTickets;
      case TicketStatus.cancelled:
        return cancelledTickets;
    }
  }
}

class TicketDashboardNotifier extends StateNotifier<TicketDashboardState> {
  final String friendshipId;
  final TicketService _service;

  final bool Function()? _sameMember;
  int _generation = 0;
  final _changes = <String, Ticket>{};
  bool get _current => mounted && (_sameMember?.call() ?? true);

  TicketDashboardNotifier(
    this.friendshipId,
    this._service, {
    bool Function()? sameMember,
  }) : _sameMember = sameMember,
       super(const TicketDashboardState());

  void setActiveTab(TicketStatus s) {
    if (!_current || state.activeTab == s) return;
    state = state.copyWith(activeTab: s);
  }

  Future<void> refresh() async {
    if (!_current) return;
    final generation = ++_generation;
    _changes.clear();
    state = state.copyWith(isLoading: true, clearError: true);
    Future<TicketListResponse> readBucket(TicketStatus status) async {
      try {
        return await _service.listTickets(
          friendshipId: friendshipId,
          status: status,
        );
      } on TicketServiceException catch (e) {
        // Withdraw all three buckets immediately, even if another request
        // failed first or is still waiting for its response.
        if (_current &&
            generation == _generation &&
            const {401, 403, 404, 410}.contains(e.statusCode)) {
          ++_generation;
          _changes.clear();
          state = TicketDashboardState(error: plainError(e));
        }
        rethrow;
      }
    }

    try {
      final results = await Future.wait(TicketStatus.values.map(readBucket));
      if (!_current || generation != _generation) return;
      // A creation or a move received during the read is newer than its
      // snapshot. Apply it only once, even if the old bucket still lists it.
      List<Ticket> bucket(TicketStatus status) => [
        for (final t in _changes.values.toList().reversed)
          if (t.status == status) t,
        for (final t in results[status.index].tickets)
          if (t.friendshipId == friendshipId &&
              t.status == status &&
              !_changes.containsKey(t.id))
            t,
      ];
      state = state.copyWith(
        openTickets: bucket(TicketStatus.open),
        closedTickets: bucket(TicketStatus.closed),
        cancelledTickets: bucket(TicketStatus.cancelled),
        isLoading: false,
      );
    } catch (e) {
      if (!_current || generation != _generation) return;
      state = state.copyWith(isLoading: false, error: plainError(e));
    } finally {
      if (generation == _generation) _changes.clear();
    }
  }

  Future<Ticket> createTicket({
    required String name,
    required TicketType type,
    required double targetAmount,
    required String targetCurrency,
    String? memo,
  }) async {
    if (!_current) throw StateError('This session has ended.');
    final ticket = await _service.createTicket(
      friendshipId: friendshipId,
      name: name,
      type: type,
      targetAmount: targetAmount,
      targetCurrency: targetCurrency,
      memo: memo,
    );
    if (!_current || ticket.friendshipId != friendshipId) {
      throw StateError('Check the original conversation before retrying.');
    }
    onRealtimeTicketCreated(ticket);
    return ticket;
  }

  /// Inject a freshly-created ticket without waiting for the dashboard
  /// REST refresh. Called from the create flow above and from socket
  /// `ticket_created` events for the counterparty's session.
  void onRealtimeTicketCreated(Ticket t) {
    if (!_current || t.friendshipId != friendshipId) return;
    if (TicketStatus.values.any(
      (s) => state.ticketsFor(s).any((x) => x.id == t.id),
    )) {
      return;
    }
    onRealtimeTicketStatusChanged(t);
  }

  /// Move a ticket between status buckets in response to a `ticket_status_changed`
  /// socket event (or local mutation).
  void onRealtimeTicketStatusChanged(Ticket t) {
    if (!_current || t.friendshipId != friendshipId) return;
    if (state.isLoading) _changes[t.id] = t;
    List<Ticket> remove(List<Ticket> source) =>
        source.where((x) => x.id != t.id).toList();
    final newOpen = remove(state.openTickets);
    final newClosed = remove(state.closedTickets);
    final newCancelled = remove(state.cancelledTickets);
    switch (t.status) {
      case TicketStatus.open:
        newOpen.insert(0, t);
        break;
      case TicketStatus.closed:
        newClosed.insert(0, t);
        break;
      case TicketStatus.cancelled:
        newCancelled.insert(0, t);
        break;
    }
    state = state.copyWith(
      openTickets: newOpen,
      closedTickets: newClosed,
      cancelledTickets: newCancelled,
    );
  }
}

final dashboardTicketServiceProvider = Provider<TicketService>(
  (ref) => TicketService.instance,
);

final ticketDashboardProvider =
    StateNotifierProvider.family<
      TicketDashboardNotifier,
      TicketDashboardState,
      String
    >((ref, friendshipId) {
      final member = ref.watch(authProvider.select((a) => a.user?.id));
      final auth = ref.read(authProvider);
      return TicketDashboardNotifier(
        friendshipId,
        ref.watch(dashboardTicketServiceProvider),
        sameMember: () => member != null && auth.user?.id == member,
      );
    });

// ─────────────────────────────────────────────────────────────────────────────
// Workspace (one notifier per ticket)
// ─────────────────────────────────────────────────────────────────────────────

class TicketWorkspaceState {
  final Ticket? ticket;
  final List<TicketMessageRow> messages;
  final bool isLoading;
  final bool isSending;
  final String? error;
  final int? counterpartyViewingUserId; // non-null while presence banner shown

  const TicketWorkspaceState({
    this.ticket,
    this.messages = const [],
    this.isLoading = false,
    this.isSending = false,
    this.error,
    this.counterpartyViewingUserId,
  });

  TicketWorkspaceState copyWith({
    Ticket? ticket,
    List<TicketMessageRow>? messages,
    bool? isLoading,
    bool? isSending,
    String? error,
    int? counterpartyViewingUserId,
    bool clearError = false,
    bool clearViewing = false,
  }) {
    return TicketWorkspaceState(
      ticket: ticket ?? this.ticket,
      messages: messages ?? this.messages,
      isLoading: isLoading ?? this.isLoading,
      isSending: isSending ?? this.isSending,
      error: clearError ? null : (error ?? this.error),
      counterpartyViewingUserId: clearViewing
          ? null
          : (counterpartyViewingUserId ?? this.counterpartyViewingUserId),
    );
  }
}

class TicketWorkspaceNotifier extends StateNotifier<TicketWorkspaceState> {
  final String ticketId;
  final TicketService _service;

  TicketWorkspaceNotifier(this.ticketId, this._service)
    : super(const TicketWorkspaceState());

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final detail = await _service.getTicket(ticketId);
      state = state.copyWith(
        ticket: detail.ticket,
        messages: detail.messages,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: plainError(e));
    }
  }

  Future<void> sendText(String content) async {
    if (content.trim().isEmpty || state.isSending) return;
    state = state.copyWith(isSending: true);
    try {
      final msg = await _service.sendMessage(
        ticketId: ticketId,
        content: content.trim(),
        type: 'TEXT',
      );
      state = state.copyWith(
        messages: [...state.messages, msg],
        isSending: false,
      );
    } catch (e) {
      state = state.copyWith(isSending: false, error: plainError(e));
    }
  }

  /// Append a real-time message arriving via socket.
  void onRealtimeMessage(TicketMessageRow msg) {
    if (msg.ticketId != ticketId) return;
    if (state.messages.any((m) => m.id == msg.id)) return; // dedup
    state = state.copyWith(messages: [...state.messages, msg]);
  }

  /// Update the local ticket status on a socket `ticket_status_changed`.
  void onRealtimeStatusChange(Ticket updated) {
    if (updated.id != ticketId) return;
    state = state.copyWith(ticket: updated);
  }

  /// Toggle the presence banner ("counterparty is viewing the ticket").
  void onRealtimePresence({required int userId, required bool viewing}) {
    if (state.ticket == null) return;
    // Ignore self-events.
    final t = state.ticket!;
    final selfId = userId == t.creatorId
        ? null // server tells us the OTHER user; if it's the creator and we ARE the creator, ignore
        : userId;
    if (selfId == null) return;
    if (viewing) {
      state = state.copyWith(counterpartyViewingUserId: userId);
    } else {
      state = state.copyWith(clearViewing: true);
    }
  }

  Future<void> close() => _change(TicketStatus.closed);
  Future<void> cancel() => _change(TicketStatus.cancelled);
  Future<void> reopen() => _change(TicketStatus.open);

  Future<void> _change(TicketStatus s) async {
    try {
      final updated = await _service.changeStatus(
        ticketId: ticketId,
        status: s,
      );
      state = state.copyWith(ticket: updated);
    } catch (e) {
      state = state.copyWith(error: plainError(e));
    }
  }

  Future<void> pingViewing(bool viewing) =>
      _service.pingPresence(ticketId: ticketId, viewing: viewing);
}

final ticketWorkspaceProvider = StateNotifierProvider.family
    .autoDispose<TicketWorkspaceNotifier, TicketWorkspaceState, String>(
      (ref, ticketId) =>
          TicketWorkspaceNotifier(ticketId, TicketService.instance),
    );
