// lib/providers/premium_chat_provider.dart
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_chat_peer.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/link_previews.dart';
import 'package:azaman/utils/chat_links.dart';
import 'package:azaman/widgets/sticker_sheet.dart'
    show chatStickers, animatedSticker;
import 'dart:convert';

// ── Context descriptor ────────────────────────────────────────────────────
enum ChatContext { friend, trade, group, ticket }

class ChatContextParams {
  final ChatContext context;
  final String contextId; // friendshipId | tradeId | groupId | ticketId
  const ChatContextParams({required this.context, required this.contextId});

  /// Stickers belong to personal friend and group chats. The server refuses
  /// them in work, ticket and trade chats (STICKERS_NOT_ALLOWED).
  bool get allowsStickers =>
      contextId.isNotEmpty &&
      switch (context) {
        ChatContext.friend || ChatContext.group => true,
        ChatContext.trade || ChatContext.ticket => false,
      };

  bool acceptsEvent(String event, Map data) => switch (event) {
    'friend_message' =>
      context == ChatContext.friend &&
          contextId.isNotEmpty &&
          data['friendshipId']?.toString() == contextId,
    'new_group_message' =>
      context == ChatContext.group &&
          contextId.isNotEmpty &&
          data['groupId']?.toString() == contextId,
    _ => true,
  };
  @override
  bool operator ==(Object other) =>
      other is ChatContextParams &&
      other.context == context &&
      other.contextId == contextId;
  @override
  int get hashCode => Object.hash(context, contextId);
}

// ── State ─────────────────────────────────────────────────────────────────
class PremiumChatState {
  final List<ChatMessage> messages; // newest-first in memory, rendered reversed
  final bool isLoading;
  final bool hasMore;
  final bool isSending;
  final String? errorMessage;
  final Set<String> typingUserIds; // users currently typing
  final Map<int, String>
  groupMemberNames; // userId -> username for group avatar labels

  /// Disappearing message timer (seconds). null = off. When set, all new
  /// outgoing messages include this in the socket payload so the backend
  /// sets expiresAt and the sweep worker eventually deletes them.
  final int? disappearAfterSeconds;

  const PremiumChatState({
    this.messages = const [],
    this.isLoading = false,
    this.hasMore = true,
    this.isSending = false,
    this.errorMessage,
    this.typingUserIds = const {},
    this.groupMemberNames = const {},
    this.disappearAfterSeconds,
  });

  /// Human-readable label for the current timer setting.
  String get disappearLabel {
    if (disappearAfterSeconds == null) return 'Off';
    final s = disappearAfterSeconds!;
    if (s < 60) return '${s}s';
    if (s < 3600) return '${s ~/ 60}m';
    if (s < 86400) return '${s ~/ 3600}h';
    return '${s ~/ 86400}d';
  }

  PremiumChatState copyWith({
    List<ChatMessage>? messages,
    bool? isLoading,
    bool? hasMore,
    bool? isSending,
    String? errorMessage,
    Set<String>? typingUserIds,
    Map<int, String>? groupMemberNames,
    int? disappearAfterSeconds,
    bool clearDisappear = false,
  }) => PremiumChatState(
    messages: messages ?? this.messages,
    isLoading: isLoading ?? this.isLoading,
    hasMore: hasMore ?? this.hasMore,
    isSending: isSending ?? this.isSending,
    errorMessage: errorMessage,
    typingUserIds: typingUserIds ?? this.typingUserIds,
    groupMemberNames: groupMemberNames ?? this.groupMemberNames,
    disappearAfterSeconds: clearDisappear
        ? null
        : (disappearAfterSeconds ?? this.disappearAfterSeconds),
  );
}

// ── Riverpod Provider ─────────────────────────────────────────────────────
final premiumChatProvider = StateNotifierProvider.autoDispose
    .family<PremiumChatNotifier, PremiumChatState, ChatContextParams>((
      ref,
      params,
    ) {
      ref.watch(authProvider.select((auth) => auth.user?.id));
      return PremiumChatNotifier(ref, params);
    });

// ── Notifier ──────────────────────────────────────────────────────────────
class PremiumChatNotifier extends StateNotifier<PremiumChatState> {
  final Ref _ref;
  final ChatContextParams _params;
  final _uuid = const Uuid();
  Timer? _typingTimer;
  static const _ackTimeout = Duration(seconds: 7);
  final Map<String, Timer> _ackTimers = {};
  Timer? _disappearSweepTimer;

  /// Where older history continues. Friend chats are read by page number and
  /// group chats by the cursor of the last answer.
  int _friendPage = 1;
  String? _groupCursor;

  /// Everything the server had up to this moment is in [state]; null until
  /// the first page has loaded.
  DateTime? _syncedTo;

  /// The connection dropped since [_syncedTo], so messages that arrive now may
  /// follow others this phone never received.
  bool _gap = false;
  bool _catchingUp = false;
  bool _catchUpAgain = false;
  int _catchUpTries = 0;
  Timer? _catchUpTimer;

  /// Older history could not be read, which is not the same as its end.
  bool _olderUnread = false;

  /// Moves on when history is dropped, so a page asked for before is ignored.
  int _historyEpoch = 0;

  /// The most pages read to close one gap. A longer absence starts again from
  /// the newest messages, and the older ones load on scroll.
  static const _maxCatchUpPages = 6;

  /// Stickers whose send was tried and not confirmed, by localId.
  final Map<String, _StickerAttempt> _stickerAttempts = {};

  /// Demo mode only: stands in for the chat server's delivered / read /
  /// typing events (see demo_chat_peer.dart). Null in every real build path.
  DemoChatPeer? _demoPeer;
  final List<Timer> _demoTimers = [];

  PremiumChatNotifier(this._ref, this._params)
    : super(const PremiumChatState()) {
    _cachedUserId = _ref.read(authProvider).user?.id.toString() ?? '';
    _init();
  }

  // The participant id is captured ONCE, while the notifier's ref is
  // alive. dispose() -> _leaveRoom() runs during container teardown
  // (screen unmount / app exit), where reading a provider throws
  // 'container already disposed' — found by the socket-scoping
  // regression suite. The room's participant id never changes mid-chat,
  // so a construction-time capture is both safe and honest.
  late final String _cachedUserId;

  // PR #165 review finding 3 — SCOPED socket lifecycle, notifier side.
  // _subscribeToSocket registers through _onSocket, which KEEPS the
  // unsubscribe closure socket.on() returns. dispose() calls exactly
  // those closures, so ONLY this notifier's handlers come off — a bare
  // socket.off(event) would also strip FriendProvider's friend_message
  // listener and any chat screen's own handlers on the same events.
  final List<Function> _socketUnsubscribers = [];

  void _onSocket(String event, Function(dynamic) handler) {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    _socketUnsubscribers.add(socket.on(event, handler));
  }

  String get _myUserId => _cachedUserId;

  void _rebindSocket() {
    _unsubscribeFromSocket();
    _gap = true;
    if (!mounted ||
        SocketService.instance.rawSocket == null ||
        _ref.read(authProvider).user?.id.toString() != _cachedUserId) {
      return;
    }
    _subscribeToSocket();
    _joinRoom();
  }

  void _init() {
    SocketService.instance.socketChanges.addListener(_rebindSocket);
    _joinRoom();
    loadMessages();
    _subscribeToSocket();
    _startDisappearSweep();
  }

  /// Every 5 seconds, remove messages whose [ChatMessage.expiresAt] has passed.
  /// This gives the UI a live "poof" effect without waiting for the backend sweep.
  void _startDisappearSweep() {
    _disappearSweepTimer?.cancel();
    _disappearSweepTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!state.messages.any((m) => m.isExpired)) return;
      final filtered = state.messages.where((m) => !m.isExpired).toList();
      state = state.copyWith(messages: filtered);
    });
  }

  void _joinRoom() {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    switch (_params.context) {
      case ChatContext.friend:
        SocketService.instance.joinFriendRoom(_params.contextId, _myUserId);
        break;
      case ChatContext.group:
        SocketService.instance.joinGroupRoom(_params.contextId, _myUserId);
        break;
      case ChatContext.trade:
        socket.emit('join_trade', {
          'tradeId': _params.contextId,
          'userId': _myUserId,
        });
        break;
      case ChatContext.ticket:
        socket.emit('join_ticket', {
          'ticketId': _params.contextId,
          'userId': _myUserId,
        });
        break;
    }
  }

  void _leaveRoom() {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    switch (_params.context) {
      case ChatContext.friend:
        SocketService.instance.leaveFriendRoom(_params.contextId, _myUserId);
        break;
      case ChatContext.group:
        SocketService.instance.leaveGroupRoom(_params.contextId, _myUserId);
        break;
      default:
        break;
    }
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    _disappearSweepTimer?.cancel();
    _catchUpTimer?.cancel();
    SocketService.instance.socketChanges.removeListener(_rebindSocket);
    for (final timer in _ackTimers.values) {
      timer.cancel();
    }
    _ackTimers.clear();
    _demoPeer?.dispose();
    for (final t in _demoTimers) {
      t.cancel();
    }
    _leaveRoom();
    _unsubscribeFromSocket();
    super.dispose();
  }

  // ── LOAD MESSAGES (paginated, newest first) ─────────────────────────────
  Future<void> loadMessages({bool loadMore = false}) async {
    if (state.isLoading) return;
    if (loadMore && !state.hasMore) return;
    state = state.copyWith(isLoading: true);
    final epoch = _historyEpoch;
    final page = loadMore ? _nextFriendPage : 1;
    if (!loadMore) _gap = false;
    try {
      final res = await apiClient.get(_messagesEndpoint(loadMore: loadMore));
      if (!mounted) return;
      if (res.statusCode != 200) throw Exception('Load failed');
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (epoch != _historyEpoch) {
        state = state.copyWith(isLoading: false);
        return;
      }
      final loaded = _parseRows(body);
      // Always sort newest-first so the reverse:true ListView shows messages
      // in the correct order regardless of the order returned by the server.
      // (friend-chat endpoint returns chronological; group-chat returns DESC.)
      // Pages may overlap when a message arrives between two reads, and a
      // message sent or received while history loads is not in the answer, so
      // the two lists are joined instead of one replacing the other.
      final merged = _joined(state.messages, loaded);
      _friendPage = page;
      _groupCursor = body['nextCursor']?.toString();
      _olderUnread = false;
      if (!loadMore) _syncedThrough(loaded);
      state = state.copyWith(
        messages: merged,
        hasMore: _params.context == ChatContext.group
            ? _groupCursor != null
            : body['hasMore'] == true,
        isLoading: false,
      );
    } catch (e) {
      if (!mounted) return;
      if (loadMore) {
        _olderUnread = true;
      } else {
        _gap = true;
      }
      state = state.copyWith(
        isLoading: false,
        hasMore: false,
        errorMessage: e.toString(),
      );
    } finally {
      if (mounted && _catchUpAgain) unawaited(catchUp());
    }
  }

  // ── CATCH UP (after a break) ────────────────────────────────────────────
  /// Brings in what was missed while the phone was offline or in the
  /// background, and the current state of what is already shown (ticks, edits,
  /// deletions). Older history, the paging position and messages still being
  /// sent stay as they are, and nothing on screen shows as loading.
  Future<void> catchUp() async {
    if (!mounted) return;
    if (state.isLoading || _catchingUp) {
      _catchUpAgain = true;
      return;
    }
    _catchUpAgain = false;
    _catchUpTimer?.cancel();
    final from = _syncedTo;
    final group = _params.context == ChatContext.group;
    if (from == null || (!group && _params.context != ChatContext.friend)) {
      return loadMessages();
    }

    _catchingUp = true;
    _gap = false;
    try {
      final rows = <ChatMessage>[];
      String? cursor;
      var page = 0;
      var more = true;
      var reached = false;
      while (more && !reached && page < _maxCatchUpPages) {
        page++;
        final res = await apiClient.get(_pageEndpoint(page, cursor));
        if (!mounted) return;
        if (res.statusCode != 200) throw Exception('Load failed');
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final loaded = _parseRows(body);
        rows.addAll(loaded);
        cursor = body['nextCursor']?.toString();
        more = group ? cursor != null : body['hasMore'] == true;
        reached = loaded.any((m) => !m.timestamp.isAfter(from));
      }

      var held = state.messages;
      if (more && !reached) {
        // Away for longer than this: the older messages held here do not join
        // on to the new ones, so they go and load again on scroll.
        final oldest = rows
            .map((m) => m.timestamp)
            .reduce((a, b) => a.isBefore(b) ? a : b);
        held = held
            .where((m) => m.id.isEmpty || !m.timestamp.isBefore(oldest))
            .toList();
        _historyEpoch++;
        _friendPage = page;
        _groupCursor = cursor;
        _olderUnread = true;
      }
      _syncedThrough(rows);
      _catchUpTries = 0;
      state = state.copyWith(
        messages: _joined(held, rows),
        hasMore: state.hasMore || _olderUnread,
      );
      _olderUnread = false;
    } catch (_) {
      if (!mounted) return;
      _syncedTo = from;
      _gap = true;
      // The network often answers a moment after the app comes back.
      if (_catchUpTries < 3) {
        _catchUpTimer = Timer(Duration(seconds: 3 << _catchUpTries++), catchUp);
      }
    } finally {
      _catchingUp = false;
      if (mounted && _catchUpAgain) unawaited(catchUp());
    }
  }

  /// The connection is back: read what it missed.
  void _onReconnected() {
    _catchUpTries = 0;
    unawaited(catchUp());
  }

  /// [state] now holds everything up to the newest of [rows].
  void _syncedThrough(List<ChatMessage> rows) {
    var newest = _syncedTo ?? DateTime.fromMillisecondsSinceEpoch(0);
    for (final m in rows) {
      if (m.timestamp.isAfter(newest)) newest = m.timestamp;
    }
    _syncedTo = newest;
  }

  List<ChatMessage> _parseRows(Map<String, dynamic> body) => [
    for (final row in (body['messages'] ?? body['data'] ?? []) as List)
      // Without a status the server only says that it has the message.
      ChatMessage.fromJson(
        row as Map<String, dynamic>,
        myUserId: _myUserId,
        initialStatus: MessageStatus.sent,
      ),
  ];

  /// [held] and the server's [rows] as one list, newest first, each message
  /// once.
  List<ChatMessage> _joined(List<ChatMessage> held, List<ChatMessage> rows) {
    final merged = [...held];
    for (final row in rows) {
      final i = merged.indexWhere((m) => _sameMessage(m, row));
      if (i < 0) {
        merged.add(row);
      } else {
        merged[i] = _refreshed(merged[i], row);
      }
    }
    merged.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    // Filter out messages that have already expired (disappearing messages)
    merged.removeWhere((m) => m.isExpired);
    return merged;
  }

  /// [held] as the server has it now. It keeps its localId, so its bubble
  /// stays the same bubble, and a tick never goes back: the server does not
  /// store "delivered", so its row may say less than this phone was told.
  ChatMessage _refreshed(ChatMessage held, ChatMessage row) {
    if (held.id.isEmpty) {
      _cancelAckTimer(held.localId);
      _stickerAttempts.remove(held.localId);
    }
    final known = held.id.isNotEmpty && held.status.index > row.status.index
        ? held.status
        : row.status;
    final keepsPreview = row.linkPreview == null && held.linkPreview != null;
    return row.copyWith(
      localId: held.localId,
      status: known == MessageStatus.failed ? row.status : known,
      linkPreview: keepsPreview ? held.linkPreview : null,
      kind: keepsPreview ? held.kind : null,
    );
  }

  static bool _sameMessage(ChatMessage a, ChatMessage b) =>
      (a.id.isNotEmpty && a.id == b.id) ||
      (a.localId.isNotEmpty && a.localId == b.localId);

  /// The friend route pages by position, and every newer message moves older
  /// ones along. Counting what is held skips the pages it already covers.
  int get _nextFriendPage {
    final held = state.messages.where((m) => m.id.isNotEmpty).length ~/ 50 + 1;
    return held > _friendPage + 1 ? held : _friendPage + 1;
  }

  String _pageEndpoint(int page, String? cursor) =>
      _params.context == ChatContext.group
      ? '/group-chats/${_params.contextId}/messages'
            '${cursor == null ? '?' : '?cursor=$cursor&'}limit=50'
      : '/friends/chat/${_params.contextId}/messages'
            '${page == 1 ? '?' : '?page=$page&'}limit=50';

  String _messagesEndpoint({bool loadMore = false}) {
    final before = loadMore ? state.messages.lastOrNull?.id : null;
    final b = before != null ? '?before=$before&limit=50' : '?limit=50';
    switch (_params.context) {
      case ChatContext.friend:
        final page = loadMore ? '?page=$_nextFriendPage&limit=50' : b;
        return '/friends/chat/${_params.contextId}/messages$page';
      case ChatContext.trade:
        return '/chat/messages/${_params.contextId}$b';
      case ChatContext.group:
        final cursor = loadMore && _groupCursor != null
            ? '?cursor=$_groupCursor&limit=50'
            : '?limit=50';
        return '/group-chats/${_params.contextId}/messages$cursor';
      case ChatContext.ticket:
        return '/tickets/${_params.contextId}/messages$b';
    }
  }

  // ── OPTIMISTIC SEND ─────────────────────────────────────────────────────
  // Creates a local placeholder immediately, then sends over socket.
  // On message_ack, placeholder is upgraded with the server ID.
  // On message_error, placeholder is marked failed (retry button shows).
  Future<void> sendTextMessage(
    String text, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) async {
    if (text.trim().isEmpty) return;
    final localId = _uuid.v4();
    final disappear = state.disappearAfterSeconds;
    final optimistic = ChatMessage.optimistic(
      localId: localId,
      senderId: _myUserId,
      senderUsername: _ref.read(authProvider).user?.username,
      text: text.trim(),
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSenderName: replyToSenderName,
      disappearAfterSeconds: disappear,
    );
    // Prepend to list (newest first)
    state = state.copyWith(messages: [optimistic, ...state.messages]);
    _emitSendEvent(
      localId,
      text.trim(),
      'TEXT',
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSenderName: replyToSenderName,
      disappearAfterSeconds: disappear,
    );

    // ── Async link preview: detect URLs in text, fetch OG metadata ─────────
    _maybeFetchLinkPreview(localId, text.trim());
  }

  /// Detects URLs in the text and fetches a link preview asynchronously.
  /// Updates the optimistic message in-place when the preview arrives.
  Future<void> _maybeFetchLinkPreview(String localId, String text) async {
    final link = firstWebLink(text);
    if (link == null || link.needsCare) return;

    // The same answer the card under the message shows, asked for once.
    final preview = await LinkPreviews.instance.of(link.uri);
    if (!mounted || preview == null) return;

    // Update the message in the list with the link preview
    final messages = state.messages;
    final idx = messages.indexWhere((m) => m.localId == localId);
    if (idx == -1) return; // message was deleted or not found

    final updated = messages[idx].copyWith(
      kind: MessageKind.link,
      linkPreview: {
        'url': preview.url,
        'title': preview.title,
        'description': preview.description,
        'image': preview.image,
        'favicon': preview.favicon,
        'siteName': preview.siteName,
        'status': preview.status,
      },
    );
    state = state.copyWith(
      messages: [
        ...messages.sublist(0, idx),
        updated,
        ...messages.sublist(idx + 1),
      ],
    );

    // Also persist the link preview to the backend via REST (fire-and-forget)
    _persistLinkPreview(localId, updated.linkPreview!);
  }

  /// Previews that arrived before the server confirmed their message.
  final Map<String, Map<String, dynamic>> _previewsToStore = {};

  /// Persists the link preview to the message on the backend. Only the direct
  /// message route keeps one; in a group each phone reads its own.
  Future<void> _persistLinkPreview(
    String localId,
    Map<String, dynamic> linkPreview,
  ) async {
    try {
      ChatMessage? msg;
      for (final m in state.messages) {
        if (m.localId == localId) {
          msg = m;
          break;
        }
      }
      if (msg == null || _params.context != ChatContext.friend) return;
      if (msg.id.isEmpty) {
        _previewsToStore[localId] = linkPreview;
        return;
      }
      await _ref
          .read(apiClientProvider)
          .patch(
            '/friends/chat/messages/${msg.id}/link-preview',
            body: {'linkPreview': linkPreview},
          );
    } catch (_) {
      // Non-critical — the preview is already shown in the UI.
    }
  }

  Future<void> sendMediaMessage({
    required String mediaUrl,
    required String mediaType,
    required String messageType,
    String? mimeType,
    int? size,
    int? duration,
    List<int>? waveformPeaks,
    Map<String, dynamic>? linkPreview,
    String? caption,
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
    int? width,
    int? height,
  }) async {
    final localId = _uuid.v4();
    final hasSize = width != null && height != null && width > 0 && height > 0;
    final kind = MessageKind.values.firstWhere(
      (k) => k.name.toUpperCase() == messageType.toUpperCase(),
      orElse: () => MessageKind.image,
    );
    final optimistic = ChatMessage.optimistic(
      localId: localId,
      senderId: _myUserId,
      text: caption ?? '',
      kind: kind,
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSenderName: replyToSenderName,
      mediaUrl: mediaUrl,
      mediaType: mediaType,
      mediaDuration: duration,
      waveformPeaks: waveformPeaks,
      metadata: hasSize
          ? {
              'media': {'width': width, 'height': height},
            }
          : null,
    );
    state = state.copyWith(messages: [optimistic, ...state.messages]);
    _emitSendEvent(
      localId,
      caption ?? '',
      messageType,
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSenderName: replyToSenderName,
      mediaUrl: mediaUrl,
      mediaType: mediaType,
      mediaMimeType: mimeType,
      mediaSize: size,
      mediaDuration: duration,
      waveformPeaks: waveformPeaks,
      linkPreview: linkPreview,
      mediaWidth: hasSize ? width : null,
      mediaHeight: hasSize ? height : null,
    );
  }

  // ── STICKERS ────────────────────────────────────────────────────────────
  /// Sends one of the app's own stickers. Returns false, and sends nothing,
  /// where stickers do not belong or when the picture is not one of ours.
  ///
  /// A sticker goes out once per attempt, over the socket or over HTTP, never
  /// both: the server cannot recognise a repeat, so a second route would post
  /// it twice. When no answer comes, the chat is read back to learn whether it
  /// arrived. It shows as sent only when the server has it.
  bool sendSticker(
    String assetPath, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) {
    if (!mounted ||
        !_params.allowsStickers ||
        !chatStickers.containsKey(assetPath)) {
      return false;
    }
    // A reply to a message the server does not have yet would lose its quote.
    final quotes = replyToId != null && replyToId.isNotEmpty;
    final sticker = ChatMessage.optimistic(
      localId: _uuid.v4(),
      senderId: _myUserId,
      senderUsername: _ref.read(authProvider).user?.username,
      text: '',
      kind: MessageKind.sticker,
      stickerAssetPath: assetPath,
      isAnimatedSticker: animatedSticker(assetPath),
      replyToId: quotes ? replyToId : null,
      replyToText: quotes ? replyToText : null,
      replyToSenderName: quotes ? replyToSenderName : null,
      disappearAfterSeconds: state.disappearAfterSeconds,
    );
    state = state.copyWith(messages: [sticker, ...state.messages]);
    _deliverSticker(sticker);
    return true;
  }

  void _deliverSticker(ChatMessage sticker) {
    final localId = sticker.localId;
    final attempt = _stickerAttempts.putIfAbsent(
      localId,
      () => _StickerAttempt.after(state.messages, sticker),
    );
    final fields = <String, dynamic>{
      'content': '',
      'stickerAssetPath': sticker.stickerAssetPath,
      'stickerIsAnimated': sticker.isAnimatedSticker,
      if (sticker.replyToId != null) 'replyToId': sticker.replyToId,
      if (sticker.replyToText != null) 'replyToText': sticker.replyToText,
      if (sticker.replyToSenderName != null)
        'replyToSenderName': sticker.replyToSenderName,
    };
    final group = _params.context == ChatContext.group;

    // An event given to a disconnected socket waits in its buffer and goes out
    // later, unseen, so the socket is used only while it is connected.
    final socket = SocketService.instance.rawSocket;
    if (socket != null && socket.connected) {
      socket.emit(group ? 'send_group_message' : 'send_friend_message_v2', {
        ...fields,
        'localId': localId,
        'senderId': _myUserId,
        'messageType': 'STICKER',
        if (group) ...{
          'groupId': _params.contextId,
          'type': 'STICKER',
        } else ...{
          'friendshipId': _params.contextId,
          'tempId': localId,
        },
        if (sticker.disappearAfterSeconds != null)
          'disappearAfterSeconds': sticker.disappearAfterSeconds,
      });
      _cancelAckTimer(localId);
      _ackTimers[localId] = Timer(_ackTimeout, () {
        _ackTimers.remove(localId);
        _settleMessage(localId);
      });
      return;
    }

    // The HTTP routes keep no disappearing timer: this sticker would stay in
    // the other person's chat for good. It waits for the connection instead.
    if (sticker.disappearAfterSeconds != null) {
      _markFailed(localId);
      return;
    }
    _postSticker(localId, attempt, {
      ...fields,
      (group ? 'type' : 'messageType'): 'STICKER',
    });
  }

  Future<void> _postSticker(
    String localId,
    _StickerAttempt attempt,
    Map<String, dynamic> body,
  ) async {
    // HTTP history has no local ID. Overlapping identical sends cannot be
    // distinguished by their picture, even after one response arrives.
    for (final other in state.messages) {
      final prior = _stickerAttempts[other.localId];
      if (other.localId != localId &&
          prior != null &&
          prior.viaHttp &&
          other.stickerAssetPath == body['stickerAssetPath']) {
        prior.ambiguous = attempt.ambiguous = true;
      }
    }
    attempt.viaHttp = true;
    try {
      final res = await apiClient.post(_httpSendEndpoint()!, body);
      final decoded = jsonDecode(res.body);
      final saved = decoded is Map ? decoded['message'] : null;
      final id = saved is Map ? saved['id']?.toString() ?? '' : '';
      if (id.isEmpty) throw const FormatException('no message id');
      if (!mounted) return;
      _confirmSent(localId, id, _serverTime(saved['createdAt']));
      if (AppConfig.demoMode) _playDemoPeer(localId);
    } on ApiException catch (e) {
      if (!mounted) return;
      // A refusal is final. A server fault may have come after the message
      // was stored.
      if (e.statusCode >= 400 && e.statusCode < 500 && e.statusCode != 408) {
        _markFailed(localId);
      } else {
        await _settleMessage(localId);
      }
    } catch (_) {
      if (mounted) await _settleMessage(localId);
    }
  }

  /// No answer came for this sticker: read the chat, then show it as sent if
  /// the server has it and as failed otherwise.
  Future<void> _settleMessage(String localId) async {
    if (!_isPending(localId)) return;
    try {
      if (await _findStoredMessage(localId)) return;
    } catch (_) {
      // Still unknown. A retry looks again before it sends.
    }
    if (_isPending(localId)) _markFailed(localId);
  }

  Future<void> _retrySticker(String localId) async {
    _updateMessage(localId, (m) {
      m.status = MessageStatus.sending;
      return m;
    });
    try {
      // The attempt before may have arrived after all.
      if (await _findStoredMessage(localId)) return;
    } catch (_) {
      if (_isPending(localId)) _markFailed(localId);
      return;
    }
    if (!_isPending(localId)) return;
    _deliverSticker(state.messages.firstWhere((m) => m.localId == localId));
  }

  bool _isPending(String localId) =>
      mounted &&
      state.messages.any(
        (m) => m.localId == localId && m.status == MessageStatus.sending,
      );

  /// Reads the newest messages and confirms the message if it is among them.
  /// Throws when the chat cannot be read, which is not the same as "not there".
  Future<bool> _findStoredMessage(String localId) async {
    final res = await apiClient.get(_messagesEndpoint());
    final rows = (jsonDecode(res.body) as Map)['messages'] as List;
    if (!mounted) return false;
    final mine = state.messages.where((m) => m.localId == localId).firstOrNull;
    if (mine == null) return false;
    if (mine.id.isNotEmpty) return true;
    final stored = [
      for (final row in rows)
        ChatMessage.fromJson(
          Map<String, dynamic>.from(row as Map),
          myUserId: _myUserId,
        ),
    ].where((m) => m.isMe && m.id.isNotEmpty);

    var found = stored.where((m) => m.localId == localId).firstOrNull;
    final attempt = _stickerAttempts[localId];
    if (found == null &&
        attempt != null &&
        attempt.viaHttp &&
        !attempt.ambiguous) {
      // The HTTP routes do not keep the localId, so the row is known by being
      // this same sticker, new since the attempt, and no other bubble's.
      found = stored
          .where(
            (m) =>
                m.localId == m.id &&
                m.kind == MessageKind.sticker &&
                m.stickerAssetPath == mine.stickerAssetPath &&
                m.timestamp.isAfter(attempt.since) &&
                !state.messages.any((o) => o.id == m.id && o.localId != m.id),
          )
          .firstOrNull;
    }
    if (found == null) return false;
    _cancelAckTimer(localId);
    _confirmSent(localId, found.id, found.timestamp);
    return true;
  }

  static DateTime _serverTime(Object? raw) =>
      DateTime.tryParse(raw?.toString() ?? '')?.toLocal() ?? DateTime.now();

  /// The server has the message as [serverId]. An HTTP send comes back to its
  /// sender in the friend room without a localId, so an echo that got here
  /// first is dropped: one message, one bubble.
  void _confirmSent(String localId, String serverId, DateTime at) {
    if (serverId.isEmpty) return;
    _stickerAttempts.remove(localId);
    if (!state.messages.any((m) => m.localId == localId)) return;
    if (state.messages.any((m) => m.id == serverId && m.localId != localId)) {
      state = state.copyWith(
        messages: state.messages
            .where((m) => m.id != serverId || m.localId == localId)
            .toList(),
      );
    }
    _updateMessage(localId, (m) => m.upgradeWithAck(serverId, at));
    final preview = _previewsToStore.remove(localId);
    if (preview != null) unawaited(_persistLinkPreview(localId, preview));
  }

  void _emitSendEvent(
    String localId,
    String content,
    String messageType, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
    String? mediaUrl,
    String? mediaType,
    String? mediaMimeType,
    int? mediaSize,
    int? mediaDuration,
    List<int>? waveformPeaks,
    Map<String, dynamic>? linkPreview,
    int? disappearAfterSeconds,
    int? mediaWidth,
    int? mediaHeight,
  }) {
    // Ticket chat has NO socket send handler on the backend by design --
    // authoritative writes are REST-only. Skip straight to HTTP.
    if (_params.context == ChatContext.ticket) {
      _sendViaHttp(
        localId,
        content,
        messageType,
        replyToId: replyToId,
        replyToText: replyToText,
        replyToSenderName: replyToSenderName,
        mediaUrl: mediaUrl,
        mediaType: mediaType,
        mediaMimeType: mediaMimeType,
        mediaSize: mediaSize,
        mediaDuration: mediaDuration,
        waveformPeaks: waveformPeaks,
        linkPreview: linkPreview,
        disappearAfterSeconds: disappearAfterSeconds,
        mediaWidth: mediaWidth,
        mediaHeight: mediaHeight,
      );
      return;
    }

    final socket = SocketService.instance.rawSocket;
    if (socket == null || !socket.connected) {
      _sendViaHttp(
        localId,
        content,
        messageType,
        replyToId: replyToId,
        replyToText: replyToText,
        replyToSenderName: replyToSenderName,
        mediaUrl: mediaUrl,
        mediaType: mediaType,
        mediaMimeType: mediaMimeType,
        mediaSize: mediaSize,
        mediaDuration: mediaDuration,
        waveformPeaks: waveformPeaks,
        linkPreview: linkPreview,
        disappearAfterSeconds: disappearAfterSeconds,
        mediaWidth: mediaWidth,
        mediaHeight: mediaHeight,
      );
      return;
    }

    final base = {
      'localId': localId,
      'senderId': _myUserId,
      'content': content,
      'messageType': messageType,
      if (replyToId != null) 'replyToId': replyToId,
      if (replyToText != null) 'replyToText': replyToText,
      if (replyToSenderName != null) 'replyToSenderName': replyToSenderName,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (mediaType != null) 'mediaType': mediaType,
      if (mediaMimeType != null) 'mediaMimeType': mediaMimeType,
      if (mediaSize != null) 'mediaSize': mediaSize,
      if (mediaDuration != null) 'mediaDuration': mediaDuration,
      if (waveformPeaks != null) 'mediaWaveformPeaks': waveformPeaks,
      if (linkPreview != null) 'linkPreview': linkPreview,
      if (mediaWidth != null) 'mediaWidth': mediaWidth,
      if (mediaHeight != null) 'mediaHeight': mediaHeight,
      if (disappearAfterSeconds != null)
        'disappearAfterSeconds': disappearAfterSeconds,
    };

    switch (_params.context) {
      case ChatContext.friend:
        socket.emit('send_friend_message_v2', {
          ...base,
          'friendshipId': _params.contextId,
          'tempId': localId,
        });
        break;
      case ChatContext.trade:
        socket.emit('send_trade_message', {
          ...base,
          'tradeId': _params.contextId,
        });
        break;
      case ChatContext.group:
        socket.emit('send_group_message', {
          ...base,
          'groupId': _params.contextId,
          'type': messageType,
        });
        break;
      case ChatContext.ticket:
        break;
    }

    // A missing acknowledgement is not proof that delivery failed.
    // Consult history before offering a retry, without replaying the send.
    _ackTimers[localId]?.cancel();
    _ackTimers[localId] = Timer(_ackTimeout, () {
      _ackTimers.remove(localId);
      _settleMessage(localId);
    });
  }

  void _cancelAckTimer(String localId) {
    _ackTimers[localId]?.cancel();
    _ackTimers.remove(localId);
  }

  Future<void> _sendViaHttp(
    String localId,
    String content,
    String messageType, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
    String? mediaUrl,
    String? mediaType,
    String? mediaMimeType,
    int? mediaSize,
    int? mediaDuration,
    List<int>? waveformPeaks,
    Map<String, dynamic>? linkPreview,
    int? disappearAfterSeconds,
    int? mediaWidth,
    int? mediaHeight,
  }) async {
    final endpoint = _httpSendEndpoint();
    if (endpoint == null) {
      _markFailed(localId);
      return;
    }

    final Map<String, dynamic> bodyMap;
    if (_params.context == ChatContext.group) {
      bodyMap = {
        'type': messageType,
        'content': content,
        if (replyToId != null) 'replyToId': replyToId,
        if (replyToText != null) 'replyToText': replyToText,
        if (replyToSenderName != null) 'replyToSenderName': replyToSenderName,
        if (mediaUrl != null)
          'media': {
            'url': mediaUrl,
            'type': mediaType,
            if (mediaMimeType != null) 'mimeType': mediaMimeType,
            if (mediaSize != null) 'size': mediaSize,
            if (mediaDuration != null) 'duration': mediaDuration,
            if (waveformPeaks != null) 'waveformPeaks': waveformPeaks,
            if (linkPreview != null) 'linkPreview': linkPreview,
            if (mediaWidth != null) 'width': mediaWidth,
            if (mediaHeight != null) 'height': mediaHeight,
          },
        if (disappearAfterSeconds != null)
          'disappearAfterSeconds': disappearAfterSeconds,
      };
    } else {
      bodyMap = {
        'content': content,
        'messageType': messageType,
        if (replyToId != null) 'replyToId': replyToId,
        if (replyToText != null) 'replyToText': replyToText,
        if (replyToSenderName != null) 'replyToSenderName': replyToSenderName,
        if (mediaUrl != null) 'mediaUrl': mediaUrl,
        if (mediaType != null) 'mediaType': mediaType,
        if (mediaMimeType != null) 'mediaMimeType': mediaMimeType,
        if (mediaSize != null) 'mediaSize': mediaSize,
        if (mediaDuration != null) 'mediaDuration': mediaDuration,
        if (waveformPeaks != null) 'mediaWaveformPeaks': waveformPeaks,
        if (linkPreview != null) 'linkPreview': linkPreview,
        if (mediaWidth != null) 'mediaWidth': mediaWidth,
        if (mediaHeight != null) 'mediaHeight': mediaHeight,
        if (disappearAfterSeconds != null)
          'disappearAfterSeconds': disappearAfterSeconds,
      };
    }

    try {
      final res = await apiClient.post(endpoint, bodyMap);
      if (!mounted) return;
      if (res.statusCode != 200 && res.statusCode != 201) {
        _markFailed(localId);
        return;
      }
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) {
        _markFailed(localId);
        return;
      }
      final serverMsg = decoded['message'];
      if (serverMsg is Map<String, dynamic>) {
        final serverId = serverMsg['id']?.toString() ?? '';
        final rawTs = serverMsg['createdAt'];
        final ts = rawTs != null
            ? (DateTime.tryParse(rawTs.toString())?.toLocal() ?? DateTime.now())
            : DateTime.now();
        if (serverId.isNotEmpty) {
          _confirmSent(localId, serverId, ts);
          if (AppConfig.demoMode) _playDemoPeer(localId);
        } else {
          _markFailed(localId);
        }
      } else {
        _markFailed(localId);
      }
    } catch (_) {
      _markFailed(localId);
    }
  }

  String? _httpSendEndpoint() {
    switch (_params.context) {
      case ChatContext.friend:
        return '/friends/chat/${_params.contextId}/messages';
      case ChatContext.group:
        return '/group-chats/${_params.contextId}/messages';
      case ChatContext.ticket:
        return '/tickets/${_params.contextId}/messages';
      case ChatContext.trade:
        return null;
    }
  }

  void retryMessage(String localId) {
    final idx = state.messages.indexWhere((m) => m.localId == localId);
    if (idx == -1) return;
    final msg = state.messages[idx];
    if (msg.status != MessageStatus.failed) return;
    if (msg.kind == MessageKind.sticker) {
      _retrySticker(localId);
      return;
    }
    _updateMessage(localId, (m) {
      m.status = MessageStatus.sending;
      return m;
    });
    _emitSendEvent(
      localId,
      msg.text,
      msg.kind.name.toUpperCase(),
      mediaUrl: msg.mediaUrl,
      mediaType: msg.mediaType,
      replyToId: msg.replyToId,
      replyToText: msg.replyToText,
      replyToSenderName: msg.replyToSenderName,
      disappearAfterSeconds: msg.disappearAfterSeconds,
    );
  }

  // ── SOCKET SUBSCRIPTIONS ────────────────────────────────────────────────
  void _subscribeToSocket() {
    // All registrations go through _onSocket (scoped lifecycle: each
    // handler's own unsubscribe closure is kept for dispose).

    // message_ack — optimistic bubble transitions sending→sent
    _onSocket('message_ack', (data) {
      if (data is! Map) return;
      final localId = data['localId']?.toString() ?? '';
      final serverId = data['id']?.toString() ?? '';
      if (localId.isEmpty || serverId.isEmpty) return;
      _cancelAckTimer(localId);
      _confirmSent(localId, serverId, _serverTime(data['createdAt']));
    });

    // legacy friend_message_saved
    _onSocket('friend_message_saved', (data) {
      if (data is! Map) return;
      final localId = data['tempId']?.toString() ?? '';
      final serverId = data['id']?.toString() ?? '';
      final ts = data['createdAt'];
      final serverTs = ts != null
          ? DateTime.tryParse(ts.toString())?.toLocal() ?? DateTime.now()
          : DateTime.now();
      if (localId.isEmpty || serverId.isEmpty) return;
      _cancelAckTimer(localId);
      _confirmSent(localId, serverId, serverTs);
    });

    // message_delivered — single→double tick (grey)
    _onSocket('message_delivered', (data) {
      if (data is! Map) return;
      final id = data['id']?.toString() ?? '';
      _updateMessageById(id, (m) {
        if (id.isNotEmpty && m.isMe && m.status == MessageStatus.sent) {
          m.status = MessageStatus.delivered;
        }
        return m;
      });
    });

    // messages_read / message_read — double tick turns blue
    _onSocket('messages_read', (data) {
      if (data is! Map) return;
      final ctxId = data['contextId']?.toString() ?? '';
      if (ctxId != _params.contextId) return;
      _markOwnRead();
    });
    // The same news from the direct-message read route.
    if (_params.context == ChatContext.friend) {
      _onSocket('friend_messages_read', (data) {
        if (data is! Map) return;
        if (data['friendshipId']?.toString() != _params.contextId ||
            data['readBy']?.toString() == _myUserId) {
          return;
        }
        _markOwnRead();
      });
    }
    _onSocket('message_read', (data) {
      if (data is! Map) return;
      final id = data['id']?.toString() ?? '';
      _updateMessageById(id, (m) {
        if (id.isNotEmpty &&
            m.isMe &&
            (m.status == MessageStatus.sent ||
                m.status == MessageStatus.delivered)) {
          m.status = MessageStatus.read;
        }
        return m;
      });
    });

    // message_error — mark optimistic as failed
    _onSocket('message_error', (data) {
      if (data is! Map) return;
      final localId = data['localId']?.toString() ?? '';
      // The server may also report a fault after it stored and confirmed the
      // message (a push that failed). That message was sent.
      if (state.messages.any((m) => m.localId == localId && m.id.isNotEmpty)) {
        return;
      }
      _cancelAckTimer(localId);
      _markFailed(localId);
    });

    // new incoming messages
    final incomingEvents = _incomingEventNames();
    for (final ev in incomingEvents) {
      _onSocket(ev, (data) {
        if (data is! Map) return;
        if (!_params.acceptsEvent(ev, data)) return;
        final incoming = ChatMessage.fromJson(
          Map<String, dynamic>.from(data),
          myUserId: _myUserId,
          initialStatus: MessageStatus.sent,
        );
        if (incoming.id.isNotEmpty &&
            state.messages.any((m) => m.id == incoming.id)) {
          return;
        }
        // De-dupe: if we already have this localId (our own optimistic echo), skip
        final localId = incoming.localId;
        if (localId.isNotEmpty) _cancelAckTimer(localId);
        if (localId.isNotEmpty &&
            state.messages.any((m) => m.localId == localId)) {
          return;
        }
        if (!_gap && _syncedTo != null) _syncedThrough([incoming]);
        state = state.copyWith(messages: [incoming, ...state.messages]);
        // Auto-mark as read if this is our own chat screen. A friend chat
        // and a group are marked by their screen instead, which knows
        // whether the message was really seen.
        if (_params.context != ChatContext.group &&
            _params.context != ChatContext.friend) {
          _markRead();
        }
      });
    }

    _onSocket('disconnect', (_) => _gap = true);

    // A mark sent just before the connection dropped may be lost. Forget it and
    // refresh, so the group screen checks again what is on show.
    if (_params.context == ChatContext.group) {
      _onSocket('connect', (_) {
        _groupReadUpTo = null;
        state = state.copyWith(errorMessage: state.errorMessage);
      });
    }
    _onSocket('connect', (_) => _onReconnected());

    // reaction_updated
    _onSocket('reaction_updated', (data) {
      if (data is! Map) return;
      final msgId = data['messageId']?.toString() ?? '';
      final rawR = data['reactions'];
      if (rawR is! Map) return;
      final newReactions = <String, List<int>>{};
      rawR.forEach((k, v) {
        if (v is List) newReactions[k.toString()] = v.whereType<int>().toList();
      });
      _updateMessageById(msgId, (m) => m.copyWith(reactions: newReactions));
    });

    // message_edited
    _onSocket('message_edited', (data) {
      if (data is! Map) return;
      final msgId = data['messageId']?.toString() ?? '';
      final newTxt = data['newContent']?.toString() ?? '';
      _updateMessageById(
        msgId,
        (m) => m.copyWith(text: newTxt, isEdited: true),
      );
    });

    // message_deleted
    _onSocket('message_deleted', (data) {
      if (data is! Map) return;
      final msgId = data['messageId']?.toString() ?? '';
      _updateMessageById(msgId, (m) => m.copyWith(isDeleted: true));
    });

    // typing_started / typing_stopped
    _onSocket('typing_started', (data) {
      if (data is! Map) return;
      final uid = data['userId']?.toString() ?? '';
      if (uid.isEmpty || uid == _myUserId) return;
      final updated = Set<String>.from(state.typingUserIds)..add(uid);
      state = state.copyWith(typingUserIds: updated);
    });
    _onSocket('typing_stopped', (data) {
      if (data is! Map) return;
      final uid = data['userId']?.toString() ?? '';
      final updated = Set<String>.from(state.typingUserIds)..remove(uid);
      state = state.copyWith(typingUserIds: updated);
    });
    // backward-compat typing aliases
    _onSocket('user_typing_personal', (d) => _handleLegacyTyping(d));
    _onSocket('user_typing_trade', (d) => _handleLegacyTyping(d));
    _onSocket('friend_typing', (d) => _handleLegacyTyping(d));
    _onSocket(
      'group_typing_started',
      (d) => _handleLegacyTyping(d, isTyping: true),
    );
    _onSocket(
      'group_typing_stopped',
      (d) => _handleLegacyTyping(d, isTyping: false),
    );
  }

  void _handleLegacyTyping(dynamic d, {bool? isTyping}) {
    if (d is! Map) return;
    final uid = (d['userId'] ?? d['friendId'])?.toString() ?? '';
    if (uid.isEmpty || uid == _myUserId) return;
    final typing = isTyping ?? (d['isTyping'] == true);
    final updated = Set<String>.from(state.typingUserIds);
    typing ? updated.add(uid) : updated.remove(uid);
    state = state.copyWith(typingUserIds: updated);
  }

  void _unsubscribeFromSocket() {
    // Only the closures registered by THIS notifier come off (each is
    // socket.on()'s own unsubscribe for the exact handler). Every other
    // component's listener on the same events stays attached — a bare
    // socket.off(event) here would deafen FriendProvider and any open
    // chat screen (PR #165 review finding 3).
    for (final off in _socketUnsubscribers) {
      (off as dynamic)();
    }
    _socketUnsubscribers.clear();
  }

  List<String> _incomingEventNames() {
    switch (_params.context) {
      case ChatContext.friend:
        return ['friend_message'];
      case ChatContext.trade:
        return ['new_trade_message', 'new_message'];
      case ChatContext.group:
        return ['new_group_message'];
      case ChatContext.ticket:
        return ['ticket_message'];
    }
  }

  // ── EMIT TYPING ─────────────────────────────────────────────────────────
  /// Set the disappearing message timer for this conversation.
  /// Pass null to disable. Common values: 30, 60, 300, 3600, 86400, 604800.
  void setDisappearTimer(int? seconds) {
    state = state.copyWith(
      disappearAfterSeconds: seconds,
      clearDisappear: seconds == null,
    );
  }

  void sendTyping(bool isTyping) {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    socket.emit('typing', {
      'userId': _myUserId,
      'context': _params.context.name,
      'contextId': _params.contextId,
      'isTyping': isTyping,
    });
  }

  // ── MARK AS READ ─────────────────────────────────────────────────────────
  void _markRead() {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    final latestId = state.messages.firstOrNull?.id ?? '';
    socket.emit('mark_messages_read', {
      'context': _params.context.name,
      'contextId': _params.contextId,
      'userId': _myUserId,
      'upToMessageId': latestId,
    });
  }

  /// The last message this connection reported as read in a group.
  String? _groupReadUpTo;

  /// Tell the server this member has read the group up to [messageId]. The
  /// caller has checked that the message is on screen. Nothing is queued while
  /// offline: the screen checks again when the connection returns. The server
  /// checks membership and never moves a mark back.
  void markGroupReadUpTo(String messageId) {
    if (_params.context != ChatContext.group ||
        messageId.isEmpty ||
        messageId == _groupReadUpTo) {
      return;
    }
    final socket = SocketService.instance.rawSocket;
    if (socket == null || !socket.connected) return;
    _groupReadUpTo = messageId;
    socket.emit('group_mark_read', {
      'groupId': _params.contextId,
      'lastMessageId': messageId,
    });
  }

  // ── REACT TO MESSAGE ─────────────────────────────────────────────────────
  void reactToMessage(String messageId, String emoji) {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) {
      if (AppConfig.demoMode) _demoEcho(messageId, (m) => _toggled(m, emoji));
      return;
    }
    socket.emit('react_to_message', {
      'messageId': messageId,
      'emoji': emoji,
      'userId': _myUserId,
      'context': _params.context.name,
      'contextId': _params.contextId,
    });
  }

  // ── EDIT MESSAGE ─────────────────────────────────────────────────────────
  void editMessage(String messageId, String newContent) {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) {
      if (AppConfig.demoMode) {
        _demoEcho(
          messageId,
          (m) => m.copyWith(text: newContent, isEdited: true),
        );
      }
      return;
    }
    socket.emit('edit_message', {
      'messageId': messageId,
      'newContent': newContent,
      'userId': _myUserId,
      'context': _params.context.name,
      'contextId': _params.contextId,
    });
  }

  // ── DELETE MESSAGE ───────────────────────────────────────────────────────
  void deleteMessage(String messageId) {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) {
      if (AppConfig.demoMode) {
        _demoEcho(messageId, (m) => m.copyWith(isDeleted: true));
      }
      return;
    }
    socket.emit('delete_message', {
      'messageId': messageId,
      'userId': _myUserId,
      'context': _params.context.name,
      'contextId': _params.contextId,
    });
  }

  /// The other person has read everything the server has from this member.
  void _markOwnRead() {
    state = state.copyWith(
      messages: [
        for (final m in state.messages)
          m.isMe &&
                  m.id.isNotEmpty &&
                  (m.status == MessageStatus.sent ||
                      m.status == MessageStatus.delivered)
              ? m.copyWith(status: MessageStatus.read)
              : m,
      ],
    );
  }

  // ── INTERNAL HELPERS ─────────────────────────────────────────────────────
  void _updateMessage(String localId, ChatMessage Function(ChatMessage) fn) {
    final idx = state.messages.indexWhere((m) => m.localId == localId);
    if (idx == -1) return;
    final list = List<ChatMessage>.from(state.messages);
    list[idx] = fn(list[idx]);
    state = state.copyWith(messages: list);
  }

  void _updateMessageById(String id, ChatMessage Function(ChatMessage) fn) {
    if (id.isEmpty) return;
    final idx = state.messages.indexWhere((m) => m.id == id || m.localId == id);
    if (idx == -1) return;
    final list = List<ChatMessage>.from(state.messages);
    list[idx] = fn(list[idx]);
    state = state.copyWith(messages: list);
  }

  /// Demo mode only: the simulated server confirms a reaction, an edit or a
  /// delete a moment after it was asked, the way the real server's update event
  /// would. Nothing changes on screen until this "server" answers.
  void _demoEcho(String messageId, ChatMessage Function(ChatMessage) apply) {
    final t = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      _updateMessageById(messageId, apply);
    });
    _demoTimers.add(t);
  }

  /// [m] with this member's [emoji] reaction added, or removed if it was there.
  ChatMessage _toggled(ChatMessage m, String emoji) {
    final me = int.tryParse(_myUserId) ?? 0;
    final next = {
      for (final e in m.reactions.entries) e.key: List<int>.from(e.value),
    };
    final who = next.putIfAbsent(emoji, () => <int>[]);
    who.contains(me) ? who.remove(me) : who.add(me);
    if (who.isEmpty) next.remove(emoji);
    return m.copyWith(reactions: next);
  }

  /// Demo mode: the simulated server confirms delivery, shows the peer typing,
  /// marks the message read and lets a short reply land.
  void _playDemoPeer(String localId) {
    final lastIncoming = state.messages
        .where((m) => !m.isMe && (m.senderUsername ?? '').isNotEmpty)
        .firstOrNull;
    _demoPeer ??= DemoChatPeer(
      peerName: lastIncoming?.senderUsername ?? 'Bella',
      peerId: lastIncoming?.senderId ?? '2',
      onStatus: (id, status) => _updateMessage(id, (m) {
        m.status = status;
        return m;
      }),
      onTyping: (typing) {
        final updated = Set<String>.from(state.typingUserIds);
        typing ? updated.add('demo-peer') : updated.remove('demo-peer');
        state = state.copyWith(typingUserIds: updated);
      },
      onReply: (reply) =>
          state = state.copyWith(messages: [reply, ...state.messages]),
    );
    _demoPeer!.play(localId);
  }

  void _markFailed(String localId) {
    if (!_isPending(localId)) return;
    _updateMessage(localId, (m) {
      m.status = MessageStatus.failed;
      return m;
    });
  }
}

/// What is known about a sticker that was sent and not yet confirmed.
class _StickerAttempt {
  _StickerAttempt(this.since);

  /// Taken before the first try. The newest message the server had is on the
  /// server's own clock; with none loaded, the phone's clock less a margin.
  factory _StickerAttempt.after(List<ChatMessage> shown, ChatMessage sticker) =>
      _StickerAttempt(
        shown.where((m) => m.id.isNotEmpty).firstOrNull?.timestamp ??
            sticker.timestamp.subtract(const Duration(minutes: 2)),
      );

  final DateTime since;

  /// Whether any try went over HTTP, where the server keeps no localId.
  bool viaHttp = false;
  bool ambiguous = false;
}
