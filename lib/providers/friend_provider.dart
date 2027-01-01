// =============================================================================
// AZAMAN V3 — FRIEND PROVIDER
//
// Riverpod ChangeNotifier for the Social Friends System.
// Manages friend list, pending requests, search, and socket events.
//
// Usage:
//   final friends = ref.watch(friendProvider);
//   ref.read(friendProvider).fetchFriends();
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/inbox/inbox_preview.dart';
import 'package:azaman/services/chat_drafts.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/premium_chat_provider.dart';

class FriendProvider with ChangeNotifier {
  final Ref _ref;
  final FriendService _service;
  int _listVersion = 0;
  List<Map<String, dynamic>> _saved = const [];
  List<Map<String, dynamic>> get offlineFriends =>
      _listRead || friends.isNotEmpty ? const [] : _saved;

  void discardOfflineList() {
    _saved = const [];
    _offlineVersion++;
    notifyListeners();
  }

  int _offlineVersion = 0;
  Future<void> _readSaved(String owner) async {
    final version = ++_offlineVersion;
    final list = await _ref
        .read(directHistoryProvider)
        .savedConversations(owner);
    if (_isDisposed ||
        _listRead ||
        version != _offlineVersion ||
        owner != _userId) {
      return;
    }
    _saved = list;
    notifyListeners();
  }

  bool _isDisposed = false;

  // ── State ─────────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> friends = [];
  List<Map<String, dynamic>> pendingRequests = [];
  List<Map<String, dynamic>> searchResults = [];
  int unreadMessageCount = 0;
  bool isLoading = false;
  String? error;

  /// Whether the friends list was ever read, and whether the last read failed:
  /// a screen must not count chats it never saw.
  bool get friendsRead => _listRead;
  bool friendsFailed = false;

  /// Whether the requests were ever read, and whether the last read failed:
  /// a screen must not say "nobody is asking" when nobody could be asked.
  bool pendingRequestsRead = false;
  bool pendingRequestsFailed = false;

  /// Non-null when the most recent user search FAILED (network/server error).
  /// UI must distinguish this from a successful empty result: an empty
  /// result is honest "no matches", an error must offer a retry.
  String? searchError;

  // ── Socket ────────────────────────────────────────────────────────────────
  io.Socket? _socket;
  bool _socketInitialized = false;

  // PR #165 review finding 3 — SCOPED socket lifecycle. The exact
  // callbacks this provider registered are kept so disconnect removes
  // ONLY them. A bare _socket.off(event) would also strip any open chat
  // screen's friend_message handler and the premium chat notifier's —
  // this provider is a SHARED listener, it must never deafen the app.
  final List<Function> _socketUnsubscribers = [];

  FriendProvider(this._ref, {FriendService? service})
    : _service = service ?? FriendService() {
    SocketService.instance.socketChanges.addListener(_rebindSocket);
    _initSocket();
  }

  // A disposed instance belongs to a member who has signed out: it gets no
  // token, so none of its unfinished work can start a request (or a socket
  // listener) under the next member's session.
  String? get _token =>
      _isDisposed ? null : _ref.read(authProvider).user?.token;
  String? get _userId => _ref.read(authProvider).user?.id;

  // ===========================================================================
  // SOCKET SETUP
  // ===========================================================================

  void _rebindSocket() {
    disconnectSocket();
    _initSocket();
  }

  void _initSocket() {
    if (_socketInitialized) return;

    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;

    _socket = socket;
    _socketInitialized = true;
    _socketUnsubscribers.clear();

    // Listen for real-time friend events (each registration's own
    // unsubscribe closure is kept for scoped removal on disconnect).
    _socketUnsubscribers.add(
      _socket!.on('friend_request_received', (data) {
        _handleFriendRequestReceived(data);
      }),
    );

    _socketUnsubscribers.add(
      _socket!.on('friend_request_accepted', (data) {
        _handleFriendRequestAccepted(data);
      }),
    );

    _socketUnsubscribers.add(
      _socket!.on('friend_message', (data) {
        _handleFriendMessage(data);
      }),
    );

    _socketUnsubscribers.add(
      _socket!.on('friend_transfer_received', (data) {
        _handleTransferReceived(data);
      }),
    );

    // The message changed may be the last one the list shows.
    for (final event in ['message_deleted', 'message_edited']) {
      _socketUnsubscribers.add(
        _socket!.on(event, (data) {
          if (data is! Map || data['context'] != 'friend') return;
          if (!_isDisposed) {
            // The conversation may no longer be mounted. Never reopen an
            // older version of a removed or edited direct message.
            final id = data['messageId']?.toString();
            final user = _userId;
            if (id != null && user != null) {
              _ref.read(directHistoryProvider).forgetMessage(user, id);
            }
            _ref
                .read(recentChatsProvider)
                .forgetMessage(data['messageId']?.toString());
          }
          if (_listRead) fetchFriends();
        }),
      );
    }

    // Whatever was sent while the connection was down never came as an event.
    _socketUnsubscribers.add(
      _socket!.on('connect', (_) {
        if (_listRead) catchUp();
      }),
    );
  }

  void _handleFriendRequestReceived(dynamic data) {
    if (data is Map<String, dynamic>) {
      // The event names the request `friendshipId`, the list names it `id`.
      final id = requestIdOf(data);
      if (id.isEmpty) return;
      pendingRequests.removeWhere((r) => requestIdOf(r) == id);
      pendingRequests.insert(0, {...data, 'id': id});
      notifyListeners();
    }
  }

  void _handleFriendRequestAccepted(dynamic data) {
    if (data is Map<String, dynamic>) {
      // Remove from pending, add to friends
      pendingRequests.removeWhere(
        (r) => requestIdOf(r) == data['friendshipId'].toString(),
      );
      fetchFriends();
      notifyListeners();
    }
  }

  // The inbox also receives socket messages when the thread is not mounted.
  // Only an existing, verified local page may be extended here. This is
  // neither a read receipt nor authority to enable sending.
  void _extendClosedChat(
    Map<String, dynamic> data,
    Map<String, dynamic> row,
    String thread,
    String sender,
  ) {
    if (_isDisposed ||
        kIsWeb ||
        row['blockedByMe'] != false ||
        thread.isEmpty ||
        sender.isEmpty ||
        row['friend'] is! Map ||
        row['friend']['id']?.toString() != sender ||
        data['metadata'] != null ||
        data['deletedAt'] != null ||
        data['isDeleted'] == true ||
        data['deleted'] == true ||
        data['id'] is! String ||
        (data['id'] as String).trim().isEmpty ||
        data['content'] is! String ||
        DateTime.tryParse(data['createdAt']?.toString() ?? '') == null) {
      return;
    }
    final user = _userId;
    if (user == null || data['receiverId']?.toString() != user) return;
    final chat = ChatContextParams(
      context: ChatContext.friend,
      contextId: thread,
    );
    if (_ref.exists(premiumChatProvider(chat))) return;
    // Preserve a reply reference without copying the original message.
    // Only plain text can extend the confirmed local history.
    final reply = data['replyToId'];
    if ((reply != null && (reply is! String || reply.trim().isEmpty)) ||
        data['forwardedFromId'] != null ||
        data['mediaUrl'] != null ||
        data['linkPreview'] != null ||
        data['forwardedFromUser'] != null) {
      return;
    }
    final message = ChatMessage.fromJson({
      if (reply != null) 'replyToId': reply,
      for (final key in ['id', 'content', 'messageType', 'createdAt'])
        key: data[key],
      'senderId': sender,
    }, myUserId: user);
    final recent = _ref.read(recentChatsProvider);
    final held = recent.of(chat);
    if (held != null && !held.messages.any((m) => m.id == message.id)) {
      final joined = [message, ...held.messages]
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      recent.keep(
        chat,
        KeptChat(
          messages: joined.take(RecentChats.page).toList(),
          hasMore: held.hasMore || joined.length > RecentChats.page,
          peer: held.peer,
        ),
      );
    }
    _ref
        .read(directHistoryProvider)
        .save(
          user,
          thread,
          sender,
          [message],
          prepend: true,
          existingOnly: true,
        );
  }

  void _handleFriendMessage(dynamic data) {
    if (data is Map<String, dynamic>) {
      // The sender is in the chat room too, so their own message arrives
      // here: it is never unread for them.
      final senderId = data['senderId']?.toString();
      final fromMe = senderId != null && senderId == _userId?.toString();
      // A line about the chat itself is nothing to read.
      final note = data['messageType'] == 'SYSTEM';
      if (!fromMe && !note) unreadMessageCount++;
      // The same preview the REST list sends: a money or media message reads
      // as its type ("[TRANSFER SENT]"), and keeps its type for the signal.
      final disappearing = InboxPreview.isDisappearing(data);
      final messageType = disappearing
          ? InboxPreview.disappearingType
          : data['messageType']?.toString();
      final isText =
          messageType == null ||
          messageType == 'TEXT' ||
          messageType == 'SYSTEM';

      // Update the friend's last message preview in the list
      final friendshipId = data['friendshipId']?.toString();
      if (friendshipId != null) {
        final idx = friends.indexWhere(
          (f) => f['friendshipId']?.toString() == friendshipId,
        );
        if (idx != -1) {
          if (!fromMe &&
              !disappearing &&
              messageType == 'TEXT' &&
              senderId != null) {
            _extendClosedChat(data, friends[idx], friendshipId, senderId);
          }
          // Phase UI-7 (2026-05-27): write the new message into the
          // nested `latestMessage` shape that matches the BE response,
          // so `_buildFriendTile` renders the preview consistently
          // whether it came from REST or this socket update. Also keep
          // the legacy flat fields for any older code path that still
          // reads them.
          final newLatest = {
            'content': disappearing
                ? InboxPreview.disappearingLabel
                : isText
                ? (data['content'] ?? data['message'] ?? '')
                : '[${messageType.replaceAll('_', ' ')}]',
            'createdAt': data['createdAt'] ?? DateTime.now().toIso8601String(),
            'isFromMe': fromMe,
            'messageType': ?messageType,
          };
          final unreadInt = friends[idx]['unreadCount'] is int
              ? friends[idx]['unreadCount'] as int
              : int.tryParse('${friends[idx]['unreadCount']}') ?? 0;
          friends[idx] = {
            ...friends[idx],
            'latestMessage': newLatest,
            'lastMessage': newLatest['content'],
            'lastMessageTime': newLatest['createdAt'],
            'unreadCount': fromMe || note ? unreadInt : unreadInt + 1,
          };
          // Re-sort by latest message time so the row jumps to the top.
          friends.sort((a, b) {
            final aTime =
                (a['latestMessage'] is Map<String, dynamic>
                    ? (a['latestMessage'] as Map<String, dynamic>)['createdAt']
                    : null) ??
                a['lastMessageTime'] ??
                '';
            final bTime =
                (b['latestMessage'] is Map<String, dynamic>
                    ? (b['latestMessage'] as Map<String, dynamic>)['createdAt']
                    : null) ??
                b['lastMessageTime'] ??
                '';
            return bTime.toString().compareTo(aTime.toString());
          });
        }
      }
      notifyListeners();
    }
  }

  /// The chat is in front of the person: nothing in it waits any more.
  void chatRead(String friendshipId) {
    final i = friends.indexWhere(
      (f) => f['friendshipId']?.toString() == friendshipId,
    );
    if (i < 0 || '${friends[i]['unreadCount'] ?? 0}' == '0') return;
    friends[i] = {...friends[i], 'unreadCount': 0};
    notifyListeners();
  }

  void _handleTransferReceived(dynamic data) {
    // Refresh friends list to show transfer message in chat preview
    fetchFriends();
  }

  // ===========================================================================
  // DATA FETCHING
  // ===========================================================================

  void _threadAccess(String id, {required bool revoked}) {
    if (id.isEmpty) return;
    final chat = ChatContextParams(context: ChatContext.friend, contextId: id);
    _ref.read(recentChatsProvider).setRevoked(chat, revoked);
    if (revoked) _ref.read(chatDraftsProvider).forgetRoom(id, group: false);
  }

  /// Only an explicit acknowledgement ends the friendship. A chat missing
  /// from a paginated or failed response says nothing about its membership.
  Future<bool> removeFriend(String id) async {
    final token = _token;
    if (id.isEmpty || token == null) return false;
    final owner = _userId;
    if (owner == null) return false;
    final removed = await _service.removeFriend(id, token);
    if (!removed || _isDisposed || _userId != owner) return false;
    _listVersion++;
    discardOfflineList();
    friends = [
      for (final row in friends)
        if ((row['friendshipId'] ?? row['id'])?.toString() != id) row,
    ];
    _threadAccess(id, revoked: true);
    final cleared = _ref.read(directHistoryProvider).forget(owner, id);
    notifyListeners();
    await cleared;
    return true;
  }

  Future<void> fetchFriends() async {
    final token = _token;
    if (token == null) return;
    _initSocket();
    final version = ++_listVersion;
    final owner = _userId;
    if (!_listRead && owner != null && _saved.isEmpty) _readSaved(owner);
    try {
      final snapshot = await _service.getFriendSnapshot(token);
      if (_isDisposed || version != _listVersion || _userId != owner) return;
      final rows = snapshot.rows;
      if (snapshot.complete && owner != null) {
        final members = <String, String>{
          for (final row in rows)
            if (row['blockedByMe'] == false)
              row['friendshipId'] as String: row['friend']['id'].toString(),
        };
        for (final row in [...friends, ..._saved]) {
          final id = (row['friendshipId'] ?? row['id'])?.toString();
          if (id != null && !members.containsKey(id)) {
            _threadAccess(id, revoked: true);
          }
        }
        _ref.read(directHistoryProvider).reconcileFriends(owner, members);
      }
      friends = rows.map(InboxPreview.friendRow).toList();
      for (final row in friends) {
        final id = (row['friendshipId'] ?? row['id'])?.toString();
        final blocked = row['blockedByMe'];
        if (id == null || id.isEmpty || blocked is! bool) continue;
        _threadAccess(id, revoked: blocked);
        if (blocked && owner != null && !snapshot.complete) {
          _ref.read(directHistoryProvider).forget(owner, id);
        }
      }
      _saved = const [];
      if (owner != null && friends.isNotEmpty) {
        _ref.read(directHistoryProvider).refreshLabels(owner, friends);
      }
      _listRead = true;
      friendsFailed = false;
      // The BE already returns rows ordered by Friendship.updatedAt DESC
      // (which is bumped by every direct message + peer transfer), so the
      // initial response ordering is correct. We re-sort defensively only
      // when the row carries a `latestMessage.createdAt` so an older BE
      // response missing that field doesn't shuffle a non-deterministic
      // ordering on top.
      friends.sort((a, b) {
        final aTime =
            (a['latestMessage'] is Map<String, dynamic>
                ? (a['latestMessage'] as Map<String, dynamic>)['createdAt']
                : null) ??
            a['lastMessageTime'] ??
            '';
        final bTime =
            (b['latestMessage'] is Map<String, dynamic>
                ? (b['latestMessage'] as Map<String, dynamic>)['createdAt']
                : null) ??
            b['lastMessageTime'] ??
            '';
        return bTime.toString().compareTo(aTime.toString());
      });
      notifyListeners();
    } catch (e) {
      debugPrint('FriendProvider.fetchFriends error: $e');
      if (!_isDisposed && version == _listVersion) {
        friendsFailed = true;
        notifyListeners();
      }
    }
  }

  Future<void> fetchPendingRequests() async {
    final token = _token;
    if (token == null) return;

    try {
      pendingRequests = await _service.getPendingRequests(token);
      pendingRequestsRead = true;
      pendingRequestsFailed = false;
      notifyListeners();
    } catch (e) {
      debugPrint('FriendProvider.fetchPendingRequests error: $e');
      pendingRequestsFailed = true;
      if (!_isDisposed) notifyListeners();
    }
  }

  /// Mutes or archives one chat in this member's own list. The list
  /// changes at once and goes back if the server refuses.
  Future<void> setChatPreference(
    String friendshipId, {
    bool? muted,
    bool? archived,
  }) async {
    final i = friends.indexWhere(
      (f) => (f['friendshipId'] ?? f['id'])?.toString() == friendshipId,
    );
    if (i < 0) return;
    final before = friends[i];
    friends[i] = {...before, 'muted': ?muted, 'archived': ?archived};
    notifyListeners();
    try {
      final res = await apiClient.put(
        '/friends/$friendshipId/chat-preferences',
        {'muted': ?muted, 'archived': ?archived},
      );
      if (res.statusCode != 200) {
        throw Exception('Chat preference refused (${res.statusCode})');
      }
      if (!_isDisposed && _userId != null) {
        _ref
            .read(directHistoryProvider)
            .refreshLabels(
              _userId!,
              friends
                  .where(
                    (row) =>
                        (row['friendshipId'] ?? row['id'])?.toString() ==
                        friendshipId,
                  )
                  .toList(),
            );
      }
    } catch (e) {
      final j = friends.indexWhere(
        (f) => (f['friendshipId'] ?? f['id'])?.toString() == friendshipId,
      );
      if (j >= 0) friends[j] = before;
      notifyListeners();
      rethrow;
    }
  }

  static int? _personIdOf(Map<String, dynamic> row) {
    final person = row['friend'];
    final id = (person is Map ? person['id'] : null) ?? row['friendId'];
    return int.tryParse('$id');
  }

  /// What the friends list says about blocking [userId]. Null when they are
  /// not in it, or the server does not say.
  bool? blockedByMe(int userId) {
    for (final row in friends) {
      if (_personIdOf(row) != userId) continue;
      final blocked = row['blockedByMe'];
      return blocked is bool ? blocked : null;
    }
    return null;
  }

  /// [userId] as the friends list has them.
  ChatPeer? peerOf(int userId) {
    for (final row in friends) {
      if (_personIdOf(row) == userId) return ChatPeer.parse(row['friend']);
    }
    return null;
  }

  /// The server confirmed a block or an unblock: the row says so at once, and
  /// the list is read again behind it.
  void markBlocked(int userId, bool blocked) {
    if (_isDisposed) return;
    _listVersion++;
    discardOfflineList();
    if (blocked) {
      final user = _userId;
      if (user != null) {
        _ref.read(directHistoryProvider).forgetPeer(user, '$userId');
      }
      _ref.read(recentChatsProvider).forgetPerson('$userId');
      _ref.read(chatDraftsProvider).forgetFriend(userId);
    }
    final i = friends.indexWhere((row) => _personIdOf(row) == userId);
    if (i < 0) return;
    final thread = (friends[i]['friendshipId'] ?? friends[i]['id'])?.toString();
    if (thread != null) _threadAccess(thread, revoked: blocked);
    friends[i] = {...friends[i], 'blockedByMe': blocked};
    notifyListeners();
    fetchFriends();
  }

  Future<void> fetchUnreadCount() async {
    final token = _token;
    if (token == null) return;

    try {
      unreadMessageCount = await _service.getUnreadCount(token);
      notifyListeners();
    } catch (e) {
      debugPrint('FriendProvider.fetchUnreadCount error: $e');
    }
  }

  // ===========================================================================
  // ACTIONS
  // ===========================================================================

  int _searchVersion = 0;
  bool isSearchingUsers = false;

  Future<void> searchUsers(String query) async {
    final token = _token;
    if (query.trim().length < 2 || token == null) {
      clearSearch();
      return;
    }
    final version = ++_searchVersion;
    isSearchingUsers = true;
    searchError = null;
    searchResults = [];
    notifyListeners();
    try {
      await Future<void>.delayed(const Duration(milliseconds: 180));
      if (_isDisposed || version != _searchVersion) return;
      final results = await _service.searchUsers(query.trim(), token);
      if (!_isDisposed && version == _searchVersion) searchResults = results;
    } catch (_) {
      if (!_isDisposed && version == _searchVersion) {
        searchError =
            'Contact search failed. Check your connection and try again.';
      }
    } finally {
      if (!_isDisposed && version == _searchVersion) {
        isSearchingUsers = false;
        notifyListeners();
      }
    }
  }

  Future<bool> sendRequest(int addresseeId, String message) async {
    final token = _token;
    if (token == null) return false;

    try {
      await _service.sendFriendRequest(addresseeId, message, token);
      // Remove from search results or mark as sent
      searchResults = searchResults.map((u) {
        if (u['id'] == addresseeId) {
          return {...u, 'requestSent': true};
        }
        return u;
      }).toList();
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('FriendProvider.sendRequest error: $e');
      error =
          cannotContactText(e) ??
          plainError(
            e,
            fallback: 'The friend request could not be sent. Try again.',
          );
      notifyListeners();
      return false;
    }
  }

  /// A request's id. A row read from the server carries `id`; one that came
  /// as a live event carries the same value as `friendshipId`.
  static String requestIdOf(Map<String, dynamic> request) =>
      (request['id'] ?? request['friendshipId'])?.toString() ?? '';

  /// Answers a friend request. Completes only when the server said yes, and
  /// throws what it said when it did not, so a screen can tell the member.
  Future<void> answerRequest(String id, {required bool accept}) async {
    final token = _token;
    if (token == null) throw StateError('Not signed in');
    if (accept) {
      await _service.acceptFriendRequest(id, token);
    } else {
      await _service.rejectFriendRequest(id, token);
    }
    pendingRequests.removeWhere((r) => requestIdOf(r) == id);
    if (accept) await fetchFriends();
    if (!_isDisposed) notifyListeners();
  }

  Future<bool> acceptRequest(String id) async {
    if (_token == null) return false;
    try {
      await answerRequest(id, accept: true);
      return true;
    } catch (e) {
      debugPrint('FriendProvider.acceptRequest error: $e');
      return false;
    }
  }

  Future<bool> rejectRequest(String id) async {
    if (_token == null) return false;
    try {
      await answerRequest(id, accept: false);
      return true;
    } catch (e) {
      debugPrint('FriendProvider.rejectRequest error: $e');
      return false;
    }
  }

  /// The list was read at least once, so there is something to bring up to
  /// date.
  bool _listRead = false;
  bool _catchingUp = false;
  bool _catchUpAgain = false;

  /// Reads the list, the requests and the unread count again after a break
  /// (the connection came back, or the app did). Nothing shows as loading, and
  /// what is on screen stays if a read fails.
  Future<void> catchUp() async {
    if (_catchingUp) {
      _catchUpAgain = true;
      return;
    }
    _catchingUp = true;
    try {
      do {
        _catchUpAgain = false;
        await Future.wait([
          fetchFriends(),
          fetchPendingRequests(),
          fetchUnreadCount(),
        ]);
      } while (_catchUpAgain && !_isDisposed);
    } finally {
      _catchingUp = false;
    }
  }

  /// Refresh all friend-related data
  Future<void> refreshAll() async {
    isLoading = true;
    notifyListeners();

    await Future.wait([
      fetchFriends(),
      fetchPendingRequests(),
      fetchUnreadCount(),
    ]);

    isLoading = false;
    notifyListeners();
  }

  /// Clear search results
  void clearSearch() {
    ++_searchVersion;
    isSearchingUsers = false;
    searchResults = [];
    searchError = null;
    notifyListeners();
  }

  // ===========================================================================
  // CLEANUP
  // ===========================================================================

  /// A request can finish after the member signed out and this instance was
  /// disposed; its result is dropped quietly.
  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    disconnectSocket();
    SocketService.instance.socketChanges.removeListener(_rebindSocket);
    super.dispose();
  }

  void disconnectSocket() {
    // Scoped removal: ONLY this provider's handlers come off; any open
    // chat screen's or notifier's listener on the same events survives.
    for (final off in _socketUnsubscribers) {
      (off as dynamic)();
    }
    _socketUnsubscribers.clear();
    _socket = null;
    _socketInitialized = false;
  }
}

// =============================================================================
// RIVERPOD HANDLE
// =============================================================================
/// One instance per signed-in member. A sign-out or account switch disposes
/// it with its friends, requests, search results and unread count, so the
/// next member always starts empty.
final friendProvider = ChangeNotifierProvider<FriendProvider>((ref) {
  ref.watch(authProvider.select((a) => a.user?.id));
  return FriendProvider(ref);
});
