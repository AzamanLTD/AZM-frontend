import 'dart:async';
import 'dart:convert';
import 'package:azaman/services/chat_notice_store.dart';
import 'package:azaman/services/delivered_chat_alerts.dart';
import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcel_request.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

/// Where the notification list stands against the server, so a screen can say
/// "loading" or "couldn't load" instead of showing an empty list that looks
/// like "nothing happened".
///
///   * [idle]: nothing has been asked yet (not signed in, or a test).
///   * [loading]: a fetch is in flight.
///   * [loaded]: the last fetch came back.
///   * [failed]: the last fetch did not reach the server or was refused.
enum NotificationLoadState { idle, loading, loaded, failed }

final notificationLoadProvider = StateProvider<NotificationLoadState>(
  (ref) => NotificationLoadState.idle,
);

class NotificationNotifier extends StateNotifier<List<AppNotification>> {
  final Ref _ref;
  // Injectable seams (defaults = production singletons) so the durable
  // dismissal contract is testable against fake HTTP + socket edges.
  final ApiClient _api;
  final SocketService? _socketOverride;
  // REVIEW GAP 5 — same-ID rollback race: a DISMISSED socket event for
  // an id is the SERVER saying that row is durably gone in every
  // session. Once recorded here, a subsequently FAILED local delete for
  // that same id can never roll the item back — the server's answer
  // outranks our rejected request. Soft dismissal is permanent
  // server-side, so ids collected here never legitimately reappear.
  final Set<String> _authoritativelyDismissed = <String>{};
  // A refresh or socket replay can race a DELETE. Keep its row hidden until
  // the response, but carry forward read receipts if the row must return.
  final Map<String, AppNotification> _pendingDismissals = {};
  Future<void> _restoring = Future.value();
  int _session = 0;
  int _request = 0;
  // Captured at construction: dispose() must not read providers (the
  // container may be mid-teardown, which crashes Riverpod).
  late final SocketService _socketService;

  NotificationNotifier(
    this._ref, {
    ApiClient? client,
    SocketService? socketService,
  }) : _api = client ?? apiClient,
       _socketOverride = socketService,
       super([]) {
    _socketService = _socketOverride ?? _ref.read(socketServiceProvider);
    _initSocketListener();
    // The list is first asked for when the member's token appears, not only
    // when this notifier is built: a cold start builds it before sign-in has
    // finished, and an empty list that never refetches is a lie.
    _ref.listen(
      authProvider.select(
        (a) => (a.user?.id, a.user?.token, a.sessionUnconfirmed),
      ),
      (previous, next) {
        final signedIn = next.$2?.isNotEmpty == true;
        if (!signedIn || previous?.$1 != next.$1 || previous?.$3 != next.$3) {
          _session++;
          _request++;
          _authoritativelyDismissed.clear();
          _pendingDismissals.clear();
          state = [];
          _restoring = _restoreChatPreviews();
          _setLoad(NotificationLoadState.idle);
        }
        if (signedIn) fetchNotifications();
      },
    );
    _restoring = _restoreChatPreviews();
    fetchNotifications();
  }

  String? get _owner {
    if (!mounted) return null;
    final auth = _ref.read(authProvider);
    final member = auth.user;
    if (auth.sessionUnconfirmed ||
        member == null ||
        member.id.isEmpty ||
        member.token.isEmpty) {
      return null;
    }
    return member.id;
  }

  List<AppNotification> get _local =>
      state.where((n) => ChatNoticeStore.local(n.id)).toList();

  Future<void> _restoreChatPreviews() async {
    final owner = _owner;
    if (owner == null) return;
    final session = _session;
    final rows = await ChatNoticeStore.load(owner);
    if (!mounted || _session != session || _owner != owner || rows.isEmpty) {
      return;
    }
    state = [...rows, ...state];
  }

  Future<void> noteChatPreview({
    required String ownerId,
    required String threadKey,
    required String messageId,
    required String title,
    required String body,
  }) async {
    if (_owner != ownerId || title.trim().isEmpty) return;
    final session = _session;
    final item = ChatNoticeStore.entry(
      owner: ownerId,
      thread: threadKey,
      message: messageId,
      created: DateTime.now(),
      title: title,
      body: body,
    );
    if (item == null) return;
    await _restoring;
    if (session != _session ||
        _owner != ownerId ||
        state.any((n) => n.id == item.id)) {
      return;
    }
    var remaining = ChatNoticeStore.limit - 1;
    state = [
      item,
      for (final row in state)
        if (!ChatNoticeStore.local(row.id) ||
            (ChatNoticeStore.threadOf(row) != threadKey && remaining-- > 0))
          row,
    ];
    await ChatNoticeStore.save(ownerId, _local);
  }

  Future<void> clearChatPreview({
    required String ownerId,
    required String threadKey,
    String? messageId,
  }) => _clearSeen(ownerId, threadKey, messageId == null ? null : {messageId});

  Future<void> _clearSeen(
    String owner,
    String thread,
    Set<String>? messages,
  ) async {
    if (_owner != owner) return;
    final session = _session;
    await _restoring;
    if (session != _session || _owner != owner) return;
    final next = state
        .where(
          (n) =>
              ChatNoticeStore.threadOf(n) != thread ||
              (messages != null &&
                  !messages.contains(n.actionPayload?['messageId'])),
        )
        .toList();
    if (next.length == state.length) return;
    state = next;
    await ChatNoticeStore.save(owner, _local);
  }

  /// Records the load state after the current build, because a provider may
  /// not change another provider while it is being built.
  void _setLoad(NotificationLoadState value) {
    final request = _request;
    Future.microtask(() {
      if (!mounted || request != _request) return;
      _ref.read(notificationLoadProvider.notifier).state = value;
    });
  }

  /// Listen for real-time notifications via the unified SocketService.
  ///
  /// Phase P3 (2026-05-25): Migrated from TradeProvider's socket to
  /// SocketService callbacks. Two distinct event channels:
  ///   - `new_notification`  → a brand-new notification arriving (BE
  ///     calls `notificationService.sendNotification`).
  ///   - `notifications_updated`  → state-of-existing-notifications
  ///     changed (Phase B2, BE PR #50). Emitted after `markAsRead`
  ///     and `markAllAsRead`. Lets other open sessions of the same
  ///     user (web + phone) stay in sync without pull-to-refresh.
  ///     Two subtypes: `MARKED_READ` (single id) and `MARKED_ALL_READ`.
  void _initSocketListener() {
    _socketService.onNewNotification(_handleNewNotification);
    _socketService.onNotificationsUpdated(_handleNotificationsUpdated);
  }

  void _handleNewNotification(Map<String, dynamic> data) {
    if (_owner == null) return;
    final recipient = data['userId'];
    final member = _ref.read(authProvider).user;
    if (recipient != null && recipient.toString() != member?.id.toString()) {
      return;
    }
    final action = data['actionPayload'];
    if (action is Map &&
        const {'OWNER_SIGNUP', 'OWNER_PURCHASE'}.contains(action['type'])) {
      if (member == null || member.role != 'ADMIN' || member.token.isEmpty) {
        return;
      }
      // Older socket payloads do not identify the recipient. Resolve them
      // through the signed-in inbox instead of displaying an unbound name.
      if (recipient == null) {
        fetchNotifications();
        return;
      }
    }
    try {
      final notification = AppNotification.fromJson(data);
      addNotification(notification);
    } catch (e) {
      debugPrint('[NotificationProvider] new_notification parse error: $e');
    }
  }

  void _handleNotificationsUpdated(Map<String, dynamic> raw) {
    if (!mounted || _ref.read(authProvider).sessionUnconfirmed) return;
    final recipient = raw['userId'];
    if (recipient != null && recipient.toString() != _owner) return;
    try {
      final type = raw['type']?.toString();
      if (type == 'MARKED_READ') {
        final id = raw['notificationId']?.toString();
        if (id != null && id.isNotEmpty && !ChatNoticeStore.local(id)) {
          _applyMarkAsReadLocal(id);
        }
      } else if (type == 'MARKED_ALL_READ') {
        _applyMarkAllAsReadLocal(includeDevice: false);
      } else if (type == 'DISMISSED') {
        // Backend E (owner-scoped soft dismissal): another session of
        // this user dismissed an item — converge by hiding it here too.
        // Idempotent: an already-absent id is a no-op.
        final id = raw['notificationId']?.toString();
        if (id != null && id.isNotEmpty && !ChatNoticeStore.local(id)) {
          _authoritativelyDismissed.add(id);
          _applyDismissedLocal(id);
        }
      }
    } catch (e) {
      debugPrint(
        '[NotificationProvider] notifications_updated parse error: $e',
      );
    }
  }

  @override
  void dispose() {
    _socketService.removeNewNotificationListener(_handleNewNotification);
    _socketService.removeNotificationsUpdatedListener(
      _handleNotificationsUpdated,
    );
    super.dispose();
  }

  /// Fetch notifications from the backend API.
  Future<void> fetchNotifications() async {
    if (_owner == null) return;
    final request = ++_request;
    try {
      _setLoad(NotificationLoadState.loading);
      final existing = {for (final n in state) n.id: n.isRead};
      final response = await _api.get('/notifications?limit=50');
      if (!mounted || request != _request) return;

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        final List notificationsJson = body['notifications'] ?? [];

        // A socket alert can arrive after the server built the list.
        final arrivals = state
            .where(
              (n) => ChatNoticeStore.local(n.id) || !existing.containsKey(n.id),
            )
            .toList();
        // Opening an alert or reading it on another device can race a
        // refresh. Keep only changes made since this request began so a
        // later refresh can still reconcile an unsuccessful read.
        final readDuringFetch = {
          for (final n in state)
            if (n.isRead && existing[n.id] == false) n.id,
        };
        final seen = arrivals.map((n) => n.id).toSet();
        final fetched = notificationsJson
            .map<AppNotification>(
              (json) => AppNotification.fromJson(
                json is Map<String, dynamic>
                    ? json
                    : Map<String, dynamic>.from(json),
              ),
            )
            .where((n) => !_hidden(n) && seen.add(n.id))
            .map(
              (n) => !n.isRead && readDuringFetch.contains(n.id)
                  ? n.copyWith(isRead: true)
                  : n,
            );
        state = [...arrivals, ...fetched];
        _setLoad(NotificationLoadState.loaded);
        debugPrint(
          '[NotificationProvider] Fetched ${state.length} notifications',
        );
      } else {
        _setLoad(NotificationLoadState.failed);
        debugPrint(
          '[NotificationProvider] Fetch failed: ${response.statusCode}',
        );
      }
    } catch (e) {
      if (!mounted || request != _request) return;
      _setLoad(NotificationLoadState.failed);
      debugPrint('[NotificationProvider] Fetch error: $e');
    }
  }

  /// User-initiated mark-as-read. Updates local state optimistically
  /// then fires the API call. The BE will emit a `notifications_updated`
  /// event back to this user's socket room; the resulting echo is a
  /// no-op because `_applyMarkAsReadLocal` is idempotent.
  void markAsRead(String id) {
    if (ChatNoticeStore.local(id)) {
      final owner = _owner;
      if (owner == null || !state.any((n) => n.id == id && !n.isRead)) return;
      _applyMarkAsReadLocal(id);
      unawaited(ChatNoticeStore.save(owner, _local));
      return;
    }
    _applyMarkAsReadLocal(id);
    _markAsReadOnServer(id);
  }

  Future<void> _markAsReadOnServer(String id) async {
    try {
      final auth = _ref.read(authProvider);
      final token = auth.user?.token;
      if (token == null) return;

      await _api.patch('/notifications/$id/read');
    } catch (e) {
      debugPrint('[NotificationProvider] markAsRead API error: $e');
    }
  }

  /// User-initiated mark-all-as-read. Same optimistic + server-call +
  /// socket-echo-is-idempotent pattern as `markAsRead`. Returns the
  /// number of rows that were actually flipped on the server (best-
  /// effort — returns null if the call failed so callers can decide
  /// whether to show an error banner).
  Future<int?> markAllAsRead() async {
    final unreadCount = state.where((n) => !n.isRead).length;
    if (unreadCount == 0) return 0;

    final count = _local.where((n) => !n.isRead).length;
    final owner = _owner;
    _applyMarkAllAsReadLocal();
    if (count > 0 && owner != null) {
      unawaited(ChatNoticeStore.save(owner, _local));
    }
    if (count == unreadCount) return count;
    final server = await _markAllAsReadOnServer();
    return server == null ? null : server + count;
  }

  Future<int?> _markAllAsReadOnServer() async {
    try {
      final auth = _ref.read(authProvider);
      final token = auth.user?.token;
      if (token == null) return null;

      final response = await _api.patch('/notifications/read-all');

      if (response.statusCode == 200) {
        try {
          final body = jsonDecode(response.body);
          final updated = body['updated'];
          if (updated is int) return updated;
          if (updated is num) return updated.toInt();
        } catch (_) {
          // Fall through: a 200 with a non-numeric body is still a
          // success from our side; we already updated local state.
        }
        return state.length - _local.length;
      }
      debugPrint(
        '[NotificationProvider] markAllAsRead failed: ${response.statusCode}',
      );
      return null;
    } catch (e) {
      debugPrint('[NotificationProvider] markAllAsRead API error: $e');
      return null;
    }
  }

  /// Local-state mutation, used by both the user-initiated path and
  /// the socket-echo path. Idempotent: calling it on an already-read
  /// notification is a no-op.
  void _applyMarkAsReadLocal(String id) {
    _rememberPendingRead(id);
    var changed = false;
    final next = state.map((n) {
      if (n.id == id && !n.isRead) {
        changed = true;
        return n.copyWith(isRead: true);
      }
      return n;
    }).toList();
    if (changed) state = next;
  }

  /// Same as `_applyMarkAsReadLocal` but for the bulk path.
  void _applyMarkAllAsReadLocal({bool includeDevice = true}) {
    if (!includeDevice) {
      // An acknowledgement from another session includes hidden rows.
      for (final id in _pendingDismissals.keys) {
        _rememberPendingRead(id);
      }
    }
    final hasAnyUnread = state.any((n) => !n.isRead);
    if (!hasAnyUnread) return;
    state = state
        .map(
          (n) => n.isRead || (!includeDevice && ChatNoticeStore.local(n.id))
              ? n
              : n.copyWith(isRead: true),
        )
        .toList();
  }

  void _rememberPendingRead(String id) {
    final row = _pendingDismissals[id];
    if (row != null && !row.isRead) {
      _pendingDismissals[id] = row.copyWith(isRead: true);
    }
  }

  bool _hidden(AppNotification row) {
    if (ChatNoticeStore.local(row.id) ||
        _authoritativelyDismissed.contains(row.id)) {
      return true;
    }
    if (!_pendingDismissals.containsKey(row.id)) return false;
    if (row.isRead) _rememberPendingRead(row.id);
    return true;
  }

  void addNotification(AppNotification notification) {
    if (_hidden(notification)) return;
    // Dedup: don't add if we already have this id
    if (state.any((n) => n.id == notification.id)) return;
    state = [notification, ...state];
    // A notice is only a hint. Read the collection code and status again
    // through the authenticated endpoint, even if the waybill is open.
    final payload = notification.actionPayload;
    final parcel = payload?['parcelId'];
    final request = payload?['requestId'];
    if (payload?['type'] == 'PARCEL_UPDATE' &&
        parcel is String &&
        isParcelId(parcel)) {
      if (_ref.exists(myParcelProvider(parcel))) {
        _ref.invalidate(myParcelProvider(parcel));
      }
      if (_ref.exists(myParcelsProvider)) {
        _ref.invalidate(myParcelsProvider);
      }
      if (_ref.exists(myParcelRequestsProvider)) {
        _ref.invalidate(myParcelRequestsProvider);
      }
    } else if (payload?['type'] == 'PARCEL_REQUEST_DECLINED' &&
        request is String &&
        isParcelId(request)) {
      if (_ref.exists(declinedParcelProvider(request))) {
        _ref.invalidate(declinedParcelProvider(request));
      }
      if (_ref.exists(myParcelRequestsProvider)) {
        _ref.invalidate(myParcelRequestsProvider);
      }
    }
  }

  /// Durable, owner-scoped dismissal — the honest delete.
  ///
  /// Backend contract (Backend E): `DELETE /api/notifications/:id` soft-
  /// dismisses the row; the server hides it from the owner's list and
  /// unread count in every session and emits `notifications_updated
  /// { type: DISMISSED }` to the owner's socket room.
  ///
  /// Honesty rules:
  ///  - Optimistic local removal keeps the swipe chip snappy, but a
  ///    REJECTED dismissal (non-200 or network failure) rolls the exact
  ///    snapshot back — an item is never silently lost locally, and the
  ///    user can tap Delete again to retry.
  ///  - Dismissal is independent of `isRead`: the rolled-back item
  ///    returns with its read state untouched; dismissing an unread
  ///    item never marks it read.
  ///  - Repeated dismissal is idempotent on both sides (server 200s on
  ///    already-dismissed rows).
  Future<bool> deleteNotification(String id) async {
    final session = _session;
    // ROLLBACK CORRECTNESS (review 4.4): the optimistic removal is
    // operation-scoped, so its rollback must be too. Restoring a FULL
    // snapshot here could resurrect an item another concurrent
    // operation had legitimately settled in the meantime — a second
    // dismissal that succeeded, or a socket DISMISSED convergence from
    // another session. Only the exact dismissed item is re-inserted,
    // and only if it is still absent.
    final index = state.indexWhere((n) => n.id == id);
    if (index < 0) return true; // already gone (idempotent dismissal)
    final dismissedItem = state[index];
    if (!ChatNoticeStore.local(id)) _pendingDismissals[id] = dismissedItem;
    state = state.where((n) => n.id != id).toList();
    if (ChatNoticeStore.local(id)) {
      final owner = _owner;
      if (owner == null) return false;
      final saved = await ChatNoticeStore.save(owner, _local);
      if (!saved &&
          mounted &&
          _session == session &&
          !_local.any(
            (row) =>
                ChatNoticeStore.threadOf(row) ==
                ChatNoticeStore.threadOf(dismissedItem),
          )) {
        _restoreDismissed(dismissedItem, index);
      }
      return saved;
    }
    try {
      final response = await _api.delete('/notifications/$id');
      if (!mounted || session != _session) return response.statusCode == 200;
      if (response.statusCode == 200) {
        _pendingDismissals.remove(id);
        _authoritativelyDismissed.add(id);
        return true;
      }
      debugPrint(
        '[NotificationProvider] dismissal rejected: ${response.statusCode}',
      );
    } catch (e) {
      debugPrint('[NotificationProvider] dismissal error: $e');
    }
    if (mounted && session == _session) {
      final row = _pendingDismissals.remove(id);
      if (row != null) _restoreDismissed(row, index);
    }
    return false;
  }

  /// Operation-scoped rollback: re-inserts exactly the item whose
  /// dismissal failed, at its original position (clamped), and only if
  /// it is not present — a concurrent settle for this id wins over the
  /// stale optimistic removal. Every OTHER item keeps whatever state
  /// the concurrent operations left it in.
  void _restoreDismissed(AppNotification item, int originalIndex) {
    // SAME-ID RACE (review gap 5): if the server has since confirmed
    // this exact item dismissed (socket DISMISSED arrived while our
    // HTTP request was in flight), the failed delete must NOT resurrect
    // it. The item stays absent and the unread count stays settled.
    if (_authoritativelyDismissed.contains(item.id)) return;
    if (state.any((n) => n.id == item.id)) return;
    final next = [...state];
    next.insert(originalIndex.clamp(0, next.length), item);
    state = next;
  }

  /// Local convergence for the socket `DISMISSED` event (another session
  /// dismissed this item). Local-only by design: the server already
  /// persisted the dismissal and broadcast it; we mirror the durable
  /// state, we do not re-request it.
  void _applyDismissedLocal(String id) {
    if (!state.any((n) => n.id == id)) return;
    state = state.where((n) => n.id != id).toList();
  }

  /// Refresh notifications from the backend (pull-to-refresh).
  Future<void> refresh() async {
    await fetchNotifications();
  }
}

final notificationProvider =
    StateNotifierProvider<NotificationNotifier, List<AppNotification>>((ref) {
      return NotificationNotifier(ref, client: ref.watch(apiClientProvider));
    });

final unreadCountProvider = Provider<int>((ref) {
  // REVIEW 4.1 — the unread count is derived from the same canonical
  // source as the overlay's visible list and counts EVERY unread
  // notification. The previous rule silently dropped unread `general`
  // notifications, so the bell badge and the panel's own unread count
  // disagreed whenever a general notice was unread.
  return ref.watch(notificationProvider).where((n) => !n.isRead).length;
});

final generalNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where((n) => n.category == NotificationCategory.general)
      .toList();
});

final securityNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where((n) => n.category == NotificationCategory.securityAccount)
      .toList();
});

final vendorNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where((n) => n.category == NotificationCategory.vendorPriority)
      .toList();
});

final adminNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where((n) => n.category == NotificationCategory.adminSystem)
      .toList();
});

// ── New category providers (used by notification_hub_screen) ──────────────────
final moneyNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where((n) => n.category == NotificationCategory.money)
      .toList();
});

final socialNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where((n) => n.category == NotificationCategory.social)
      .toList();
});

final chatNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where((n) => n.category == NotificationCategory.chat)
      .toList();
});

final systemNotificationsProvider = Provider<List<AppNotification>>((ref) {
  return ref
      .watch(notificationProvider)
      .where(
        (n) =>
            n.category == NotificationCategory.system ||
            n.category == NotificationCategory.adminSystem ||
            n.category == NotificationCategory.vendorPriority,
      )
      .toList();
});

/// Opening a chat from a deep link should not build the notification center
/// or trigger a server fetch. Only remove a message actually seen on screen.
Future<void> clearSeenChatPreviews(
  WidgetRef ref, {
  required String ownerId,
  required String threadKey,
  required Iterable<String> messageIds,
}) async {
  final auth = ref.read(authProvider);
  if (auth.sessionUnconfirmed ||
      auth.user?.id != ownerId ||
      auth.user?.token.isNotEmpty != true) {
    return;
  }
  final ids = messageIds.toSet();
  if (ids.isEmpty) return;
  for (final id in ids) {
    unawaited(
      DeliveredChatAlerts.clear(
        ownerId: ownerId,
        threadKey: threadKey,
        messageId: id,
      ),
    );
  }
  if (ref.exists(notificationProvider)) {
    await ref
        .read(notificationProvider.notifier)
        ._clearSeen(ownerId, threadKey, ids);
  } else {
    await ChatNoticeStore.clearStored(ownerId, threadKey, ids);
  }
}
