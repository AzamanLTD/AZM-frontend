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
import 'package:azaman/services/chat_media_service.dart';
import 'dart:convert';

// ── Context descriptor ────────────────────────────────────────────────────
enum ChatContext { friend, trade, group, ticket }

class ChatContextParams {
  final ChatContext context;
  final String contextId; // friendshipId | tradeId | groupId | ticketId
  const ChatContextParams({required this.context, required this.contextId});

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
    .family<PremiumChatNotifier, PremiumChatState, ChatContextParams>(
      (ref, params) => PremiumChatNotifier(ref, params),
    );

// ── Notifier ──────────────────────────────────────────────────────────────
class PremiumChatNotifier extends StateNotifier<PremiumChatState> {
  final Ref _ref;
  final ChatContextParams _params;
  final _uuid = const Uuid();
  Timer? _typingTimer;
  static const _ackTimeout = Duration(seconds: 7);
  final Map<String, Timer> _ackTimers = {};
  Timer? _disappearSweepTimer;

  /// Demo mode only: stands in for the chat server's delivered / read /
  /// typing events (see demo_chat_peer.dart). Null in every real build path.
  DemoChatPeer? _demoPeer;
  final List<Timer> _demoTimers = [];

  PremiumChatNotifier(this._ref, this._params)
    : super(const PremiumChatState()) {
    _init();
  }

  // The participant id is captured ONCE, while the notifier's ref is
  // alive. dispose() -> _leaveRoom() runs during container teardown
  // (screen unmount / app exit), where reading a provider throws
  // 'container already disposed' — found by the socket-scoping
  // regression suite. The room's participant id never changes mid-chat,
  // so a construction-time capture is both safe and honest.
  late final String _cachedUserId =
      _ref.read(authProvider).user?.id.toString() ?? '';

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

  void _init() {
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
    try {
      final before = loadMore && state.messages.isNotEmpty
          ? state.messages.last.id
          : null;
      final endpoint = _messagesEndpoint(before: before);
      final res = await apiClient.get(endpoint);
      if (res.statusCode != 200) throw Exception('Load failed');
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final rawList = (body['messages'] ?? body['data'] ?? []) as List;
      final loaded = rawList
          .map(
            (j) => ChatMessage.fromJson(
              j as Map<String, dynamic>,
              myUserId: _myUserId,
              initialStatus: MessageStatus.read,
            ),
          )
          .toList();
      // Always sort newest-first so the reverse:true ListView shows messages
      // in the correct order regardless of the order returned by the server.
      // (friend-chat endpoint returns chronological; group-chat returns DESC.)
      final merged = loadMore ? [...state.messages, ...loaded] : loaded;
      merged.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      // Filter out messages that have already expired (disappearing messages)
      merged.removeWhere((m) => m.isExpired);
      state = state.copyWith(
        messages: merged,
        hasMore: body['hasMore'] == true,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        hasMore: false,
        errorMessage: e.toString(),
      );
    }
  }

  String _messagesEndpoint({String? before}) {
    final b = before != null ? '?before=$before&limit=50' : '?limit=50';
    switch (_params.context) {
      case ChatContext.friend:
        return '/friends/chat/${_params.contextId}/messages$b';
      case ChatContext.trade:
        return '/chat/messages/${_params.contextId}$b';
      case ChatContext.group:
        return '/group-chats/${_params.contextId}/messages$b';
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

  /// URL regex — detects http(s) links in text messages.
  static final _urlRegex = RegExp(
    r'https?://[\w-]+(\.[\w-]+)+[\w.,@?^=%&:/~+#-]*',
    caseSensitive: false,
  );

  /// Detects URLs in the text and fetches a link preview asynchronously.
  /// Updates the optimistic message in-place when the preview arrives.
  Future<void> _maybeFetchLinkPreview(String localId, String text) async {
    final match = _urlRegex.firstMatch(text);
    if (match == null) return;

    final url = match.group(0)!;
    final mediaService = ChatMediaService.instance;
    final preview = await mediaService.fetchLinkPreview(url);
    if (preview == null || !preview.hasUsefulMetadata) return;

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

  /// Persists the link preview to the message on the backend.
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
      if (msg?.id == null) return;
      await _ref
          .read(apiClientProvider)
          .patch(
            '/friends/chat/messages/${msg!.id}/link-preview',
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
  }) async {
    final localId = _uuid.v4();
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
    );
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
      );
      return;
    }

    final socket = SocketService.instance.rawSocket;
    if (socket == null) {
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

    // Safety-net watchdog. Cancelled by _cancelAckTimer() the instant any
    // ack-style event lands for this localId (message_ack, friend_message_saved,
    // or the room broadcast echoing our own message back to us).
    _ackTimers[localId]?.cancel();
    _ackTimers[localId] = Timer(_ackTimeout, () {
      _ackTimers.remove(localId);
      final stillPending = state.messages.any(
        (m) => m.localId == localId && m.status == MessageStatus.sending,
      );
      if (stillPending) {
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
        );
      }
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
        if (disappearAfterSeconds != null)
          'disappearAfterSeconds': disappearAfterSeconds,
      };
    }

    try {
      final res = await apiClient.post(endpoint, bodyMap);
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
          _updateMessage(localId, (m) => m.upgradeWithAck(serverId, ts));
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
      final ts = data['createdAt'];
      final serverTs = ts != null
          ? DateTime.tryParse(ts.toString())?.toLocal() ?? DateTime.now()
          : DateTime.now();
      _cancelAckTimer(localId);
      _updateMessage(localId, (m) => m.upgradeWithAck(serverId, serverTs));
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
      _cancelAckTimer(localId);
      _updateMessage(localId, (m) => m.upgradeWithAck(serverId, serverTs));
    });

    // message_delivered — single→double tick (grey)
    _onSocket('message_delivered', (data) {
      if (data is! Map) return;
      final id = data['id']?.toString() ?? '';
      _updateMessageById(id, (m) {
        m.status = MessageStatus.delivered;
        return m;
      });
    });

    // messages_read / message_read — double tick turns blue
    _onSocket('messages_read', (data) {
      if (data is! Map) return;
      final ctxId = data['contextId']?.toString() ?? '';
      if (ctxId != _params.contextId) return;
      final updated = state.messages.map((m) {
        if (m.isMe && m.status != MessageStatus.read) {
          m.status = MessageStatus.read;
        }
        return m;
      }).toList();
      state = state.copyWith(messages: updated);
    });
    _onSocket('message_read', (data) {
      if (data is! Map) return;
      final id = data['id']?.toString() ?? '';
      _updateMessageById(id, (m) {
        m.status = MessageStatus.read;
        return m;
      });
    });

    // message_error — mark optimistic as failed
    _onSocket('message_error', (data) {
      if (data is! Map) return;
      _markFailed(data['localId']?.toString() ?? '');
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
        state = state.copyWith(messages: [incoming, ...state.messages]);
        // Auto-mark as read if this is our own chat screen. A group is
        // marked by its screen instead (markGroupReadUpTo), which knows
        // whether the message was really seen.
        if (_params.context != ChatContext.group) _markRead();
      });
    }

    // A mark sent just before the connection dropped may be lost. Forget it and
    // refresh, so the group screen checks again what is on show.
    if (_params.context == ChatContext.group) {
      _onSocket('connect', (_) {
        _groupReadUpTo = null;
        state = state.copyWith(errorMessage: state.errorMessage);
      });
    }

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
    _updateMessage(localId, (m) {
      m.status = MessageStatus.failed;
      return m;
    });
  }
}
