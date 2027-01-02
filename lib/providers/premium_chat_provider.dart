// lib/providers/premium_chat_provider.dart
import 'dart:async';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:http/http.dart' as http;
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_chat_peer.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/chat_drafts.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/e2ee/friend_consent.dart';
import 'package:azaman/services/e2ee/friend_device.dart';
import 'package:azaman/services/e2ee/friend_transport.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/link_previews.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/utils/chat_links.dart';
import 'package:azaman/widgets/sticker_sheet.dart'
    show chatStickers, animatedSticker;
import 'dart:convert';

/// Said when the server no longer counts this member in the group.
const String kNoLongerInGroup = 'You are no longer in this group.';

// ── Context descriptor ────────────────────────────────────────────────────
enum ChatContext { friend, trade, group, ticket }

enum FriendSearch { unavailable, onDevice, server }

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
    'friend_message' || 'new_friend_message' =>
      context == ChatContext.friend &&
          contextId.isNotEmpty &&
          data['friendshipId']?.toString() == contextId,
    'new_group_message' =>
      context == ChatContext.group &&
          contextId.isNotEmpty &&
          data['groupId']?.toString() == contextId,
    _ => true,
  };

  /// Whether a "typing" event is about this chat. A member is in the room of
  /// every chat that is open on the screen stack, and hears them all.
  bool acceptsTyping(Map data) {
    final kind = data['context']?.toString();
    if (kind != null && kind != context.name) return false;
    final id = data['contextId'] ?? data['groupId'] ?? data['friendshipId'];
    return id == null || id.toString() == contextId;
  }

  @override
  bool operator ==(Object other) =>
      other is ChatContextParams &&
      other.context == context &&
      other.contextId == contextId;
  @override
  int get hashCode => Object.hash(context, contextId);
}

/// What came of looking for one message ([PremiumChatNotifier.bringIn]).
enum FoundMessage {
  /// It is in the list now.
  here,

  /// Deleted, disappeared, or never part of this chat.
  gone,

  /// The chat could not be read that far.
  notRead,
}

// ── State ─────────────────────────────────────────────────────────────────
class PremiumChatState {
  /// Null means the target may still be on an older page. A message past
  /// its deadline is unavailable even before the next cleanup sweep.
  FoundMessage? loadedTarget(String id) {
    if (id.isEmpty) return FoundMessage.gone;
    for (final message in messages) {
      if (message.id == id || message.localId == id) {
        return message.isDeleted || message.isExpired
            ? FoundMessage.gone
            : FoundMessage.here;
      }
    }
    return null;
  }

  final List<ChatMessage> messages; // newest-first in memory, rendered reversed
  final bool isLoading;
  final bool readingPhone;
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

  /// Group chats: the server says this member is not in the group any more.
  final bool noLongerMember;

  /// Friend chats: the other person. Null until the chat has said.
  final ChatPeer? peer;

  const PremiumChatState({
    this.messages = const [],
    this.isLoading = false,
    this.readingPhone = false,
    this.hasMore = true,
    this.isSending = false,
    this.errorMessage,
    this.typingUserIds = const {},
    this.groupMemberNames = const {},
    this.disappearAfterSeconds,
    this.noLongerMember = false,
    this.peer,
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
    bool? readingPhone,
    bool? hasMore,
    bool? isSending,
    String? errorMessage,
    Set<String>? typingUserIds,
    Map<int, String>? groupMemberNames,
    int? disappearAfterSeconds,
    bool clearDisappear = false,
    bool? noLongerMember,
    ChatPeer? peer,
    bool clearError = false,
  }) => PremiumChatState(
    messages: messages ?? this.messages,
    isLoading: isLoading ?? this.isLoading,
    readingPhone: isLoading == false
        ? false
        : readingPhone ?? this.readingPhone,
    hasMore: hasMore ?? this.hasMore,
    isSending: isSending ?? this.isSending,
    // Kept until the next read: an event in the meantime does not turn a
    // failed load into an empty chat.
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    typingUserIds: typingUserIds ?? this.typingUserIds,
    groupMemberNames: groupMemberNames ?? this.groupMemberNames,
    disappearAfterSeconds: clearDisappear
        ? null
        : (disappearAfterSeconds ?? this.disappearAfterSeconds),
    noLongerMember: noLongerMember ?? this.noLongerMember,
    peer: peer ?? this.peer,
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
  // A socket snapshot may arrive while a history page is in flight, even
  // before its message first appears. Keep it only until that read finishes.
  final _reactionReads = <Map<String, Map<String, List<int>>>>{};
  final _contentReads = <Map<String, ChatMessage Function(ChatMessage)>>{};
  int _catchUpTries = 0;
  Timer? _catchUpTimer;

  /// Older history could not be read, which is not the same as its end.
  bool _olderUnread = false;

  /// Moves on when history is dropped, so a page asked for before is ignored.
  int _historyEpoch = 0;

  /// The most pages read to close one gap. A longer absence starts again from
  /// the newest messages, and the older ones load on scroll.
  static const _maxCatchUpPages = 6;

  /// Messages this phone wrote here and the server has not confirmed, by
  /// localId. The outbox keeps the same objects across a restart.
  final Map<String, UnsentMessage> _unsent = {};
  late final ChatOutbox _outbox;
  int? _outboxGeneration;
  bool get _sameSession =>
      AppConfig.demoMode ||
      (_myUserId.isNotEmpty && _outboxGeneration == _outbox.generation);
  late final ChatFiles _files;

  /// Moves on whenever the socket connection ends.
  int _connection = 0;

  /// The connection each unconfirmed socket send went out on.
  final Map<String, int> _sentOn = {};

  /// Sent on a connection that looks open while the server cannot be reached.
  /// It may still carry the message, so it is not sent again until the
  /// connection ends or has had time to deliver it.
  final Map<String, Timer> _held = {};
  static const _holdTime = Duration(seconds: 60);

  bool _resuming = false;
  bool _resumeAgain = false;
  int _resumeTries = 0;
  Timer? _resumeTimer;

  final RecentChats _recent;

  /// Messages shown from the last visit that the server has not been asked
  /// about yet. Its first answer confirms or removes each of them.
  Set<String> _fromLastVisit = const {};

  /// Demo mode only: stands in for the chat server's delivered / read /
  /// typing events (see demo_chat_peer.dart). Null in every real build path.
  DemoChatPeer? _demoPeer;
  final List<Timer> _demoTimers = [];

  PremiumChatNotifier(this._ref, this._params)
    : _recent = _ref.read(recentChatsProvider),
      super(const PremiumChatState()) {
    _cachedUserId = _ref.read(authProvider).user?.id.toString() ?? '';
    _outbox = _ref.read(chatOutboxProvider);
    _files = _ref.read(chatFilesProvider);
    if (_pilot && !kIsWeb && _direct) {
      _ref.listen(
        authProvider.select(
          (auth) =>
              (auth.user?.id, auth.isAuthenticated && !auth.sessionUnconfirmed),
        ),
        (_, next) {
          if (!mounted || next.$1 != _myUserId || !encryptionRequired) return;
          _privateConfirmationChanged(next.$2);
        },
      );
    }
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

  /// Things to tell the member once, in plain words.
  Stream<String> get notices => _notices.stream;
  final _notices = StreamController<String>.broadcast();

  void _onSocket(String event, Function(dynamic) handler) {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    _socketUnsubscribers.add(socket.on(event, handler));
  }

  String get _myUserId => _cachedUserId;

  void _rebindSocket() {
    _unsubscribeFromSocket();
    _gap = true;
    _connectionEnded();
    if (!mounted ||
        SocketService.instance.rawSocket == null ||
        _ref.read(authProvider).user?.id.toString() != _cachedUserId) {
      return;
    }
    _subscribeToSocket();
    _joinRoom();
  }

  bool get _direct =>
      _params.context == ChatContext.friend && !AppConfig.demoMode;
  // Enrollment is closed unless a native test build and the relay both
  // enable it. A server lock is sticky even on a build without the pilot.
  static const _pilot = bool.fromEnvironment('AZAMAN_FRIEND_TEXT_PILOT');
  bool _modeKnown = false;
  String? _draftPeer;
  bool _hasDraftAccess = false;

  bool get canQueueText =>
      mounted &&
      _sameSession &&
      !_denied &&
      !state.noLongerMember &&
      !encryptionRequired &&
      !privateTextPending;

  void _forgetDraft() {
    if (_params.context != ChatContext.friend &&
        _params.context != ChatContext.group) {
      return;
    }
    final drafts = _ref.read(chatDraftsProvider);
    if (drafts.owner == _myUserId) {
      drafts.forgetRoom(
        _params.contextId,
        group: _params.context == ChatContext.group,
      );
    }
  }

  /// A cached message list alone never authorizes reading a previous draft.
  ChatDraftSlot? draftFor(ChatDrafts drafts, {int? friend}) {
    final group = _params.context == ChatContext.group;
    if (drafts.owner != _myUserId ||
        _myUserId.isEmpty ||
        !canQueueText ||
        !_hasDraftAccess ||
        state.disappearAfterSeconds != null ||
        (group && friend != null) ||
        (!group &&
            (!_direct ||
                friend == null ||
                _draftPeer != '$friend' ||
                !_ordinarySearchConfirmed))) {
      return null;
    }
    return (store: drafts, key: (room: _params.contextId, friend: friend));
  }

  bool _ordinarySearchConfirmed = false;

  void _confirmMode(Map<String, dynamic> body) {
    _modeKnown = true;
    if (_params.context == ChatContext.group) _denied = false;
    // An old history response may predate one or both consent flags. It
    // cannot authorize sending search terms, even on an empty first page.
    _ordinarySearchConfirmed =
        body['encryptionRequired'] == false &&
        body['encryptionPending'] == false;
    _hasDraftAccess = true;
    final peer = body['friend'];
    _draftPeer = peer is Map ? peer['id']?.toString() : null;
    if (_direct && (!_ordinarySearchConfirmed || _draftPeer == null)) {
      _forgetDraft();
    }
  }

  FriendSearch get friendSearch {
    if (!mounted || _params.context != ChatContext.friend || _denied) {
      return FriendSearch.unavailable;
    }
    if (AppConfig.demoMode) return FriendSearch.server;
    final auth = _ref.read(authProvider);
    if (!_sameSession ||
        auth.user?.id.toString() != _myUserId ||
        !auth.isAuthenticated ||
        auth.sessionUnconfirmed) {
      return FriendSearch.unavailable;
    }
    if (_privateOnly || _privatePending) return FriendSearch.onDevice;
    if (!_modeKnown) return FriendSearch.unavailable;
    return _ordinarySearchConfirmed
        ? FriendSearch.server
        : FriendSearch.onDevice;
  }

  /// Search results can outlive the session or a message withdrawal.
  /// Only a confirmed ordinary chat may page back to an unloaded match.
  bool canOpenFriendResult(String id) {
    final mode = friendSearch;
    if (mode == FriendSearch.unavailable || id.isEmpty) return false;
    for (final message in state.messages) {
      if (message.id != id) continue;
      return !message.isDeleted &&
          !message.isExpired &&
          (!message.isEncrypted || message.decryptedText != null);
    }
    return mode == FriendSearch.server;
  }

  /// A delayed request belongs to the original account and connection.
  bool Function() guardFriendSearch() {
    final connection = _connection;
    final allowed = friendSearch == FriendSearch.server;
    return () =>
        allowed &&
        connection == _connection &&
        friendSearch == FriendSearch.server;
  }

  /// A story checks the accepted friendship, peer and both privacy flags
  /// again over HTTP before sending. Losing the socket invalidates search,
  /// but must not force a previously ordinary chat to be opened just to
  /// perform that check. A connection change during the check cancels it.
  /// This guard is a local veto only, never permission to send by itself.
  bool Function() guardStoryReply() {
    if (AppConfig.demoMode) return guardFriendSearch();
    final connection = _connection;
    bool current() {
      if (!mounted ||
          _connection != connection ||
          !_direct ||
          _denied ||
          !_sameSession ||
          _privateOnly ||
          _privatePending) {
        return false;
      }
      final auth = _ref.read(authProvider);
      return auth.user?.id == _myUserId &&
          auth.isAuthenticated &&
          !auth.sessionUnconfirmed &&
          // A newly created conversation may still be reading its first page.
          // The story checks a fresh page for this exact peer and both consent
          // flags before sending. A known incomplete response still vetoes it,
          // as does a pilot device that may be restoring a local approval.
          (_ordinarySearchConfirmed || (!_modeKnown && !_pilot));
    }

    final allowed = current();
    return () => allowed && current();
  }

  bool get _canSendOrdinary =>
      !_direct || (_sameSession && _modeKnown && !_privateOnly && !_denied);

  void _stopPlainOutbox() {
    for (final id in _unsent.keys.toList()) {
      _cancelAckTimer(id);
      _markFailed(
        id,
        reason: 'Private chat. Review this message before sending again.',
      );
    }
  }

  bool _privateOnly = false;
  bool _privatePending = false;
  bool _deliveringPrivate = false;
  // Keep the submitted words only for a retry in this session. The durable
  // outbox holds the sealed packet alone, never a draft or a guessed copy.
  ({String localId, String text})? _privateAttempt;
  final _withdrawnPrivate = <String>{};
  bool get privateTextPending => _privatePending;
  bool get encryptionRequired => _direct && _privateOnly;

  // A lapse and reconfirmation can both arrive before the next frame.
  // Retire the old draft even if the composer never painted a locked state.
  int _privateComposerRevision = 0;
  int get privateComposerRevision => _privateComposerRevision;

  void _privateConfirmationChanged(bool confirmed) {
    // Retire reads from both sides of the gap. Only a new authorized history
    // response can establish the peer again. Unlike a refusal, this must not
    // erase the device vault or discard an unconfirmed sealed delivery.
    _changes++;
    _verifiedPeer = null;
    _privateAttempt = null;
    if (!confirmed) _privateComposerRevision++;
    state = state.copyWith(
      messages: [
        for (final message in state.messages)
          if (message.isEncrypted)
            message.copyWith(clearDecryptedText: true)
          else
            message,
      ],
    );
    if (confirmed && _sameSession) unawaited(catchUp());
  }

  bool get canReviewEncryption =>
      _pilot &&
      !kIsWeb &&
      mounted &&
      _direct &&
      !_denied &&
      _sameSession &&
      (int.tryParse(_verifiedPeer ?? '') ?? 0) > 0 &&
      (int.tryParse(_myUserId) ?? 0) > 0 &&
      _ref.read(authProvider).isAuthenticated &&
      !_ref.read(authProvider).sessionUnconfirmed &&
      _knownPeer() == _verifiedPeer &&
      _ref.read(authProvider).user?.id.toString() == _myUserId &&
      state.disappearAfterSeconds == null;

  FriendDevice _privateDevice({bool erasing = false}) {
    if (!canReviewEncryption) throw StateError('Chat unavailable');
    final generation = _changes;
    final peer = _verifiedPeer;
    return FriendDevice(
      account: int.parse(_myUserId),
      isCurrent: () =>
          mounted &&
          canReviewEncryption &&
          // A second withdrawal must not cancel the first queued erasure.
          (erasing || generation == _changes) &&
          peer == _verifiedPeer,
      transport: FriendApi(apiClient),
    );
  }

  Future<FriendReview> inspectEncryption() async {
    final device = _privateDevice();
    final peer = int.parse(_verifiedPeer!);
    await device.enroll();
    final result = await device.inspect(
      friendship: _params.contextId,
      peer: peer,
    );
    _observeMode(
      result.required || result.consented || result.change != PhoneChange.none,
    );
    return result;
  }

  Future<FriendReview> approveEncryption(FriendReview review) async {
    if (review.friendship != _params.contextId ||
        review.account.toString() != _myUserId ||
        review.peer.toString() != _verifiedPeer ||
        _unsent.isNotEmpty ||
        _deliveringPrivate) {
      throw StateError('Finish pending delivery first');
    }
    final device = _privateDevice();
    // The member has chosen private delivery. A delayed or lost receipt
    // cannot tell us whether the other phone has already confirmed.
    // Pause plain writes now, without claiming the exchange is ready.
    _observeMode(true);
    return device.approve(review);
  }

  void _observeMode(bool required) {
    if (!_direct || !required || _privateOnly || !mounted) return;
    _privateOnly = true;
    _forgetDraft();
    _stopPlainOutbox();
    _typingTimer?.cancel();
    state = state.copyWith();
  }

  Future<void> _checkPending() async {
    if (!encryptionRequired || !canReviewEncryption) return;
    try {
      final device = _privateDevice();
      final pending = await device.hasPending(
        friendship: _params.contextId,
        peer: int.parse(_verifiedPeer!),
      );
      if (mounted && device.isCurrent() && pending != _privatePending) {
        _privatePending = pending;
        state = state.copyWith();
      }
    } catch (_) {
      // Losing access to the vault never reopens the ordinary composer.
    }
  }

  // Explicit actions for the closed pilot only. A transfer requires a fresh
  // approved device pair and may never fall back to ordinary chat history.
  FriendDevice _transferDevice() {
    if (!encryptionRequired || _deliveringPrivate || state.isLoading) {
      throw StateError('Refresh private history before transferring');
    }
    return _privateDevice();
  }

  Future<Uint8List> backupRecentPrivateText(SecretKey recoveryKey) =>
      _transferDevice().backupRecentText(
        friendship: _params.contextId,
        peer: int.parse(_verifiedPeer!),
        recoveryKey: recoveryKey,
        withdrawn: _withdrawnPrivate,
      );

  Future<({int restored, int present, int unavailable})>
  restoreRecentPrivateText(SecretKey recoveryKey, Uint8List archive) async {
    final device = _transferDevice();
    final result = await device.restoreRecentText(
      friendship: _params.contextId,
      peer: int.parse(_verifiedPeer!),
      recoveryKey: recoveryKey,
      archive: archive,
      withdrawn: _withdrawnPrivate,
    );
    if (device.isCurrent()) await loadMessages();
    return result;
  }

  Future<bool> sendPrivateText(String text) => _privateSend(text.trim());
  Future<bool> retryPrivateText() => _privateSend(null);

  Future<bool> _privateSend(String? value) async {
    if (!encryptionRequired ||
        !canReviewEncryption ||
        _deliveringPrivate ||
        value?.isEmpty == true ||
        (value == null) != privateTextPending) {
      return false;
    }
    // The retry keeps its original envelope. This attempt key is only
    // used locally to apply the same visible-chat sound rules.
    final revision = _privateComposerRevision;
    final attempt = _uuid.v4();
    final draft = value == null
        ? _privateAttempt
        : (localId: attempt, text: value);
    _deliveringPrivate = true;
    try {
      final device = _privateDevice();
      _rememberSend(attempt);
      final peer = int.parse(_verifiedPeer!);
      final id = value == null
          ? await device.retry(friendship: _params.contextId, peer: peer)
          : await device.send(
              friendship: _params.contextId,
              peer: peer,
              localId: attempt,
              text: value,
            );
      if (!device.isCurrent()) return false;
      _privatePending = false;
      _privateAttempt = null;
      _soundConfirmed(attempt, id);
      // A history request started before this receipt cannot verify it.
      // Let that page finish before fetching the matching confirmed row.
      while (device.isCurrent() && state.isLoading) {
        await stream.firstWhere(
          (s) => !s.isLoading,
          orElse: () => const PremiumChatState(),
        );
      }
      if (!device.isCurrent()) return false;
      // Only server rows become messages. Never enqueue, unfurl or quote
      // plaintext via the ordinary outbox, even on a timeout.
      await _loadMessages(
        sent: draft == null
            ? null
            : (
                device: device,
                id: id,
                localId: draft.localId,
                text: draft.text,
              ),
      );
      return mounted && revision == _privateComposerRevision;
    } catch (_) {
      if (!mounted || revision != _privateComposerRevision) return false;
      await _checkPending();
      if (mounted &&
          revision == _privateComposerRevision &&
          canReviewEncryption &&
          _privatePending) {
        _privateAttempt = draft;
      }
      return false;
    } finally {
      _audibleSends.remove(attempt);
      _deliveringPrivate = false;
    }
  }

  Future<void> _erasePrivate(Set<String> ids) async {
    if (ids.isEmpty || !encryptionRequired || !canReviewEncryption) return;
    _withdrawnPrivate.addAll(ids);
    try {
      await _privateDevice(erasing: true).forgetWithdrawn(
        friendship: _params.contextId,
        peer: int.parse(_verifiedPeer!),
        ids: ids,
      );
    } catch (_) {
      // The tombstone still wins. The next confirmed page retries erasure.
    }
  }

  Future<void> _openPrivateRows(
    List<ChatMessage> rows,
    Iterable<dynamic> source, {
    ({FriendDevice device, String id, String localId, String text})? sent,
  }) async {
    if (!encryptionRequired || !canReviewEncryption) return;
    final device = sent?.device ?? _privateDevice();
    final peer = int.parse(_verifiedPeer!);
    final friendship = _params.contextId;
    // Deleted rows no longer have envelope metadata. Only an explicit,
    // scoped deletion can erase local history, never a missing page.
    final withdrawn = <String>{
      for (final raw in source)
        if (raw is Packet &&
            raw['id'] is String &&
            (raw['id'] as String).isNotEmpty &&
            raw['friendshipId'] == friendship &&
            ((raw['senderId'] == peer && raw['receiverId'] == device.account) ||
                (raw['senderId'] == device.account &&
                    raw['receiverId'] == peer)) &&
            DateTime.tryParse(raw['deletedAt']?.toString() ?? '') != null)
          raw['id'] as String,
    };
    if (withdrawn.isNotEmpty) {
      await _erasePrivate(withdrawn);
      if (!device.isCurrent()) return;
    }
    final privateRows =
        rows
            .where(
              (m) =>
                  m.isEncrypted &&
                  m.senderId == (m.isMe ? device.account : peer).toString(),
            )
            .toList()
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    if (privateRows.isEmpty) return;
    final originals = <String, Packet>{
      for (final raw in source)
        if (raw is Packet && raw['id'] is String) raw['id'] as String: raw,
    };
    // Never invent a missing receiver, expiry, or conversation from screen
    // state. Only the server row which passed the contact checks may open.
    try {
      await device.verifyAccess(friendship: friendship, peer: peer);
    } catch (_) {
      return;
    }
    for (final row in privateRows) {
      if (!device.isCurrent()) return;
      if (_withdrawnPrivate.contains(row.id)) continue;
      final original = originals[row.id];
      if (original == null ||
          original['receiverId'] != (row.isMe ? peer : device.account) ||
          original['senderId'] != (row.isMe ? device.account : peer) ||
          original['friendshipId'] != friendship ||
          original['content'] != '' ||
          original['deletedAt'] != null ||
          original['messageType'] != 'TEXT' ||
          !original.containsKey('expiresAt') ||
          original['expiresAt'] != null ||
          original['metadata'] is! Packet) {
        continue;
      }
      if (row.isDeleted || row.isExpired || row.id.isEmpty) continue;
      try {
        final String? clear;
        if (row.isMe) {
          clear = await device.sentText(
            friendship: friendship,
            peer: peer,
            message: original,
            // sentText also checks its live receipt against the exact
            // envelope. A restored or unrelated retry supplies no draft.
            confirmedText:
                sent != null &&
                    sent.id == row.id &&
                    original['localId'] == sent.localId
                ? sent.text
                : null,
          );
        } else {
          final envelope = original['metadata']['e2ee'];
          if (envelope is! Packet) continue;
          final cached = await device.cachedIncoming(
            friendship: friendship,
            peer: peer,
            id: row.id,
            envelope: envelope,
          );
          if (_withdrawnPrivate.contains(row.id)) continue;
          clear =
              cached ??
              await device.receive(
                friendship: friendship,
                peer: peer,
                message: original,
              );
        }
        if (clear == null || _withdrawnPrivate.contains(row.id)) continue;
        if (!device.isCurrent()) return;
        _updateMessageById(
          row.id,
          (m) =>
              m.isEncrypted &&
                  m.senderId == row.senderId &&
                  m.expiresAt == null &&
                  m.isMe == row.isMe &&
                  !m.isDeleted &&
                  !m.isExpired &&
                  m.metadata?['e2ee']?['ct'] == row.metadata?['e2ee']?['ct']
              ? m.copyWith(decryptedText: clear)
              : m,
        );
      } catch (_) {
        // Preserve a generic placeholder for an unreadable or changed device.
      }
    }
  }

  bool _denied = false;
  int _changes = 0;
  String? _verifiedPeer;
  String? _localBefore;

  // A server snapshot may predate a live delivery or send acknowledgement.
  // Only carry confirmed rows received during that read into its disk page.
  final _liveReads = <Set<String>>{};

  void _deliveredDuringRead(String id) {
    if ((!_direct && !_groupHistory) || id.isEmpty) return;
    for (final ids in _liveReads) {
      ids.add(id);
    }
  }

  List<ChatMessage> _diskPage(List<ChatMessage> rows, Set<String> live) {
    if (live.isEmpty) return rows.reversed.toList();
    final fetched = {for (final row in rows) row.id};
    return [
      for (final row in state.messages)
        if (live.contains(row.id) && !fetched.contains(row.id)) row,
      ...rows.reversed,
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  bool _readingLocal = false;

  // A cached account id alone is not proof of a current friendship.
  String? _knownPeer() {
    if (!_direct || !_ref.exists(friendProvider)) return null;
    for (final row in _ref.read(friendProvider).friends) {
      if ((row['friendshipId'] ?? row['id'])?.toString() != _params.contextId) {
        continue;
      }
      if (row['blockedByMe'] != false) return null;
      final person = row['friend'];
      final id = (person is Map ? person['id'] : row['friendId'])?.toString();
      return id != null && id.isNotEmpty && id != _myUserId ? id : null;
    }
    return null;
  }

  // Only first paint and local scrolling can use a saved contact. Sending,
  // receipts and encryption approval still require the live friendship.
  String? _displayPeer() {
    final confirmed = _knownPeer();
    if (confirmed != null || !_direct || !_ref.exists(friendProvider)) {
      return confirmed;
    }
    for (final row in _ref.read(friendProvider).offlineFriends) {
      if (row['friendshipId'] == _params.contextId && row['friend'] is Map) {
        return row['friend']['id']?.toString();
      }
    }
    return null;
  }

  void _forgetPictures() {
    _hasDraftAccess = false;
    _forgetDraft();
    _recent.forget(_params);
    unawaited(
      ChatPictureIndex.forget(
        _myUserId,
        _params.context.name,
        _params.contextId,
      ),
    );
  }

  bool get _groupHistory =>
      _params.context == ChatContext.group && !AppConfig.demoMode;

  String? _groupMembership() {
    if (!_groupHistory ||
        !_sameSession ||
        state.noLongerMember ||
        _ref.read(authProvider).user?.id.toString() != _myUserId) {
      return null;
    }
    final id = _params.contextId;
    final groups = _ref.exists(groupListProvider)
        ? _ref.read(groupListProvider).valueOrNull
        : null;
    final details = groupDetailProvider(id);
    final detail = _ref.exists(details) ? _ref.read(details) : null;
    if (detail is AsyncData<GroupSummary?> && detail.value == null) return null;
    final failure = detail?.error;
    if (failure is ApiException &&
        {401, 403, 404}.contains(failure.statusCode)) {
      return null;
    }
    final listed = groups?.where((g) => g.id == id).firstOrNull;
    final current = detail?.valueOrNull;
    final key = listed?.historyMembership(_myUserId);
    if (groups != null && key == null) return null;
    if (current == null) return key;
    final confirmed = current.historyMembership(_myUserId);
    return current.id == id && (key == null || key == confirmed)
        ? confirmed
        : null;
  }

  String? _historyIdentity() {
    if (_direct) return _displayPeer();
    final verified = _groupMembership();
    if (verified != null ||
        !_groupHistory ||
        !_ref.exists(offlineGroupsProvider) ||
        state.noLongerMember ||
        (_ref.exists(groupListProvider) &&
            _ref.read(groupListProvider).hasValue)) {
      return verified;
    }
    final details = groupDetailProvider(_params.contextId);
    if (_ref.exists(details)) {
      final detail = _ref.read(details);
      final error = detail.error;
      if (detail.hasValue ||
          error is ApiException && {401, 403, 404}.contains(error.statusCode)) {
        return null;
      }
    }
    return _ref
        .read(offlineGroupsProvider)
        .unwrapPrevious()
        .valueOrNull
        ?.where((g) => g.thread == _params.contextId)
        .firstOrNull
        ?.membership;
  }

  void _storeGroup(
    List<ChatMessage> rows,
    String? membership, {
    bool prepend = false,
    bool older = false,
    bool hasMore = false,
  }) {
    if (membership == null ||
        _denied ||
        state.disappearAfterSeconds != null ||
        membership != _groupMembership()) {
      return;
    }
    final details = groupDetailProvider(_params.contextId);
    final group =
        (_ref.exists(groupListProvider)
            ? _ref
                  .read(groupListProvider)
                  .valueOrNull
                  ?.where((g) => g.id == _params.contextId)
                  .firstOrNull
            : null) ??
        (_ref.exists(details) ? _ref.read(details).valueOrNull : null);
    unawaited(
      _ref
          .read(directHistoryProvider)
          .saveGroup(
            _myUserId,
            _params.contextId,
            membership,
            rows,
            name: group?.name,
            muted: group?.muted ?? false,
            archived: group?.archived ?? false,
            prepend: prepend,
            older: older,
            hasMore: hasMore,
          ),
    );
  }

  void _forgetHistory() {
    _localBefore = null;
    if (_groupHistory && _sameSession) {
      _changes++;
      _recent.forget(_params);
      unawaited(
        _ref
            .read(directHistoryProvider)
            .forgetGroup(_myUserId, _params.contextId),
      );
      _ref.invalidate(offlineGroupsProvider);
    }
    if (!_direct) return;
    if (_verifiedPeer != null && _pilot && !kIsWeb && _sameSession) {
      final peer = int.tryParse(_verifiedPeer!);
      if (peer != null && int.tryParse(_myUserId) != null) {
        final device = FriendDevice(
          account: int.parse(_myUserId),
          isCurrent: () => mounted && _sameSession,
          transport: FriendApi(apiClient),
        );
        unawaited(
          device
              .forgetIncoming(friendship: _params.contextId, peer: peer)
              .catchError((_) {}),
        );
      }
    }
    _verifiedPeer = null;
    _privateAttempt = null;
    _privatePending = false;
    if (mounted && _privateOnly) {
      state = state.copyWith(
        messages: [
          for (final m in state.messages) m.copyWith(clearDecryptedText: true),
        ],
      );
    }
    _changes++;
    _recent.forget(_params);
    unawaited(
      _ref.read(directHistoryProvider).forget(_myUserId, _params.contextId),
    );
  }

  void _rememberDirect(
    Map<String, dynamic> body,
    List<ChatMessage> page,
    int changes, {
    bool older = false,
  }) {
    if (!_direct || !_sameSession || changes != _changes) return;
    _denied = false;
    final peer = _knownPeer();
    final friend = body['friend'];
    // A valid server page can beat the friend list on a cold open. A list
    // still in flight is not a reason to erase the previous phone history.
    if (peer == null &&
        _displayPeer() != null &&
        friend is Map &&
        friend['id']?.toString() == _displayPeer() &&
        body['disappearAfterSeconds'] == null &&
        !_privateOnly &&
        !_privatePending &&
        body['success'] != false) {
      if ((body['messages'] ?? body['data']) is List) {
        unawaited(
          _ref
              .read(directHistoryProvider)
              .save(
                _myUserId,
                _params.contextId,
                _displayPeer()!,
                page,
                older: older,
                hasMore: body['hasMore'] == true,
              ),
        );
      }
      return;
    }
    // A direct link may open before either contact list is available.
    // Never destroy or acknowledge local rows on an unverified peer alone.
    if (peer == null &&
        _displayPeer() == null &&
        (!_ref.exists(friendProvider) ||
            (!_ref.read(friendProvider).friendsRead &&
                _ref.read(friendProvider).friends.isEmpty)) &&
        friend is Map &&
        friend['id'] != null &&
        body['disappearAfterSeconds'] == null &&
        body['success'] != false &&
        !_privateOnly &&
        !_privatePending) {
      return;
    }
    if (peer == null ||
        friend is! Map ||
        friend['id']?.toString() != peer ||
        body['disappearAfterSeconds'] != null ||
        body['success'] == false) {
      _forgetHistory();
      return;
    }
    _verifiedPeer = peer;
    if (_privateOnly || _privatePending) {
      unawaited(
        _ref.read(directHistoryProvider).forget(_myUserId, _params.contextId),
      );
      return;
    }
    if ((body['messages'] ?? body['data']) is! List) return;
    _storeDirect(peer, page, older: older, hasMore: body['hasMore'] == true);
    if (!older) {
      final label = _ref
          .read(friendProvider)
          .friends
          .where(
            (row) =>
                (row['friendshipId'] ?? row['id'])?.toString() ==
                _params.contextId,
          )
          .toList();
      _ref.read(directHistoryProvider).refreshLabels(_myUserId, label);
    }
  }

  void _storeDirect(
    String peer,
    List<ChatMessage> page, {
    bool prepend = false,
    bool older = false,
    bool hasMore = false,
  }) {
    if (_privateOnly || _privatePending || _knownPeer() != peer) return;
    final socket = SocketService.instance.rawSocket;
    final changes = _changes;
    unawaited(
      _ref
          .read(directHistoryProvider)
          .save(
            _myUserId,
            _params.contextId,
            peer,
            page,
            prepend: prepend,
            older: older,
            hasMore: hasMore,
            onStored: (ids) {
              // Never buffer a private receipt across sign-out or socket
              // replacement. A reconnect saves the confirmed page again.
              if (!mounted ||
                  !_sameSession ||
                  changes != _changes ||
                  _verifiedPeer != peer ||
                  _knownPeer() != peer ||
                  _ref.read(authProvider).user?.id.toString() != _myUserId ||
                  socket == null ||
                  !identical(socket, SocketService.instance.rawSocket) ||
                  !socket.connected) {
                return;
              }
              socket.emit('friend_messages_stored', {
                'friendshipId': _params.contextId,
                'messageIds': ids,
              });
            },
          ),
    );
  }

  Future<void> _showStoredPage(int changes, int epoch) async {
    // A delayed disk read must never resurrect a cleared, refused or
    // already refreshed page, even if the fresh page contained no rows.
    bool eligible() =>
        mounted &&
        _sameSession &&
        !_denied &&
        !state.noLongerMember &&
        !_privateOnly &&
        !_privatePending &&
        _historyEpoch == epoch &&
        changes == _changes &&
        _syncedTo == null &&
        _ref.read(authProvider).user?.id.toString() == _myUserId;
    if (!eligible()) return;
    final peer = _historyIdentity();
    if (peer == null) return;
    final history = _ref.read(directHistoryProvider);
    final rows = _direct
        ? await history.restore(_myUserId, _params.contextId, peer)
        : await history.restoreGroup(_myUserId, _params.contextId, peer);
    if (rows.isEmpty || !eligible() || _historyIdentity() != peer) return;
    _localBefore = rows.length == DirectHistory.pageSize ? rows.last.id : null;
    final ids = {for (final m in state.messages) m.id};
    _fromLastVisit = {
      ..._fromLastVisit,
      for (final m in rows)
        if (!ids.contains(m.id)) m.id,
    };
    state = state.copyWith(
      // The stored page has no remote pagination cursor. Do not show an
      // older-page spinner until the server supplies one.
      hasMore: false,
      messages: _joined(
        state.messages,
        rows.where((m) => !ids.contains(m.id)).toList(),
      ),
    );
  }

  // The phone cursor belongs only to this offline view. It must never move
  // the network page number or imply that a message was just read.
  Future<void> _showOlderLocal(String cursor) async {
    if (_readingLocal ||
        _privateOnly ||
        _privatePending ||
        _denied ||
        !_sameSession) {
      return;
    }
    final peer = _historyIdentity();
    if (peer == null) return;
    final epoch = _historyEpoch;
    final changes = _changes;
    _readingLocal = true;
    try {
      final history = _ref.read(directHistoryProvider);
      final rows = _direct
          ? await history.older(_myUserId, _params.contextId, peer, cursor)
          : await history.restoreGroup(
              _myUserId,
              _params.contextId,
              peer,
              before: cursor,
            );
      if (!mounted ||
          !_sameSession ||
          _localBefore != cursor ||
          _syncedTo != null ||
          _privateOnly ||
          _privatePending ||
          _denied ||
          state.noLongerMember ||
          _historyEpoch != epoch ||
          _changes != changes ||
          _historyIdentity() != peer ||
          _ref.read(authProvider).user?.id.toString() != _myUserId) {
        return;
      }
      _localBefore = rows.length == DirectHistory.pageSize
          ? rows.last.id
          : null;
      if (rows.isEmpty) return;
      final held = {for (final m in state.messages) m.id};
      final more = rows.where((m) => !held.contains(m.id)).toList();
      _fromLastVisit = {..._fromLastVisit, for (final m in more) m.id};
      state = state.copyWith(messages: _joined(state.messages, more));
    } finally {
      _readingLocal = false;
    }
  }

  void _showLastVisit() {
    if (_direct &&
        _ref.exists(friendProvider) &&
        _ref
            .read(friendProvider)
            .friends
            .any(
              (row) =>
                  (row['friendshipId'] ?? row['id'])?.toString() ==
                      _params.contextId &&
                  row['blockedByMe'] == true,
            )) {
      _forgetHistory();
      return;
    }
    final kept = _recent.of(_params);
    if (kept == null) return;
    _observeMode(kept.messages.any((m) => m.isEncrypted));
    final messages = kept.messages.where((m) => !m.isExpired).toList();
    _fromLastVisit = {for (final m in messages) m.id};
    state = state.copyWith(
      messages: messages,
      hasMore: kept.hasMore,
      peer: kept.peer,
    );
  }

  void _keepForNextVisit() {
    // Never read this time: what is kept is still the best there is.
    if (_syncedTo == null || _denied || state.noLongerMember) return;
    final known = [
      for (final m in state.messages)
        if (m.id.isNotEmpty && !m.isExpired)
          // The phone's copy goes with this visit (see dispose).
          m.isEncrypted
              ? m.copyWith(clearDecryptedText: true)
              : m.localFile == null
              ? m
              : m.copyWith(dropLocalFile: true),
    ];
    _recent.keep(
      _params,
      KeptChat(
        messages: known.take(RecentChats.page).toList(),
        hasMore: state.hasMore || known.length > RecentChats.page,
        peer: state.peer,
      ),
    );
  }

  /// [held] without the messages of the last visit that are not in the
  /// server's newest [rows]: deleted since, or too old to join on to them.
  List<ChatMessage> _stillThere(
    List<ChatMessage> held,
    List<ChatMessage> rows,
  ) {
    final shown = _fromLastVisit;
    _fromLastVisit = const {};
    if (shown.isEmpty) return held;
    final there = {for (final row in rows) row.id};
    return [
      for (final m in held)
        if (!shown.contains(m.id) || there.contains(m.id)) m,
    ];
  }

  void _init() {
    SocketService.instance.socketChanges.addListener(_rebindSocket);
    _showLastVisit();
    _joinRoom();
    _restoreUnsent();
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
    _privateAttempt = null;
    _outbox.removeListener(_afterUnlock);
    _keepForNextVisit();
    for (final m in state.messages) {
      final file = m.localFile;
      if (file != null && m.id.isNotEmpty) unawaited(_files.drop(file));
    }
    for (final timer in _resting.values) {
      timer.cancel();
    }
    _typingTimer?.cancel();
    _disappearSweepTimer?.cancel();
    _catchUpTimer?.cancel();
    _resumeTimer?.cancel();
    for (final timer in _held.values) {
      timer.cancel();
    }
    SocketService.instance.socketChanges.removeListener(_rebindSocket);
    for (final timer in _ackTimers.values) {
      timer.cancel();
    }
    _ackTimers.clear();
    for (final attempt in _acts.values) {
      attempt.timer.cancel();
      attempt.editResult?.complete(false);
    }
    _acts.clear();
    _demoPeer?.dispose();
    for (final t in _demoTimers) {
      t.cancel();
    }
    _leaveRoom();
    _unsubscribeFromSocket();
    _notices.close();
    super.dispose();
  }

  // ── LOAD MESSAGES (paginated, newest first) ─────────────────────────────
  Future<void> loadMessages({bool loadMore = false}) =>
      _loadMessages(loadMore: loadMore);

  Future<void> _loadMessages({
    bool loadMore = false,
    ({FriendDevice device, String id, String localId, String text})? sent,
  }) async {
    if (loadMore &&
        (_direct || _groupHistory) &&
        _localBefore != null &&
        _syncedTo == null) {
      return _showOlderLocal(_localBefore!);
    }
    if (state.isLoading) return;
    if (loadMore && !state.hasMore) return;
    final membership = _groupMembership();
    final local = _direct || (_groupHistory && _historyIdentity() != null);
    final checkingPhone =
        local && !loadMore && state.messages.isEmpty && _syncedTo == null;
    state = state.copyWith(
      isLoading: true,
      readingPhone: checkingPhone,
      clearError: true,
    );
    final modeConnection = _connection;
    final epoch = _historyEpoch;
    final changes = _changes;
    // Read the phone and the server concurrently. Only the server confirms
    // membership, encryption mode, pagination and send permissions.
    final stored = local && !loadMore
        ? _showStoredPage(changes, epoch).whenComplete(() {
            if (checkingPhone &&
                mounted &&
                _historyEpoch == epoch &&
                state.readingPhone) {
              state = state.copyWith(readingPhone: false);
            }
          })
        : null;
    final page = loadMore ? _nextFriendPage : 1;
    if (!loadMore) _gap = false;
    final updates = <String, Map<String, List<int>>>{};
    final live = <String>{};
    if (local && !loadMore) _liveReads.add(live);
    _reactionReads.add(updates);
    final content = <String, ChatMessage Function(ChatMessage)>{};
    _contentReads.add(content);
    try {
      final res = await apiClient.get(_messagesEndpoint(loadMore: loadMore));
      if (!mounted) return;
      if (res.statusCode != 200) throw Exception('Load failed');
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (epoch != _historyEpoch) {
        state = state.copyWith(isLoading: false);
        return;
      }
      _readTimer(body);
      final loaded = _parseRows(body, content: content);
      if (!loadMore &&
          modeConnection == _connection &&
          body['success'] != false &&
          (body['messages'] ?? body['data']) is List) {
        _confirmMode(body);
      }
      // Always sort newest-first so the reverse:true ListView shows messages
      // in the correct order regardless of the order returned by the server.
      // (friend-chat endpoint returns chronological; group-chat returns DESC.)
      // Pages may overlap when a message arrives between two reads, and a
      // message sent or received while history loads is not in the answer, so
      // the two lists are joined instead of one replacing the other.
      final merged = _joined(
        loadMore ? state.messages : _stillThere(state.messages, loaded),
        loaded,
        updates: updates,
      );
      _friendPage = page;
      _groupCursor = body['nextCursor']?.toString();
      _olderUnread = false;
      if (!loadMore) {
        _localBefore = null;
        _syncedThrough(loaded);
      }
      if (_direct) {
        _rememberDirect(
          body,
          _diskPage(loaded, live),
          changes,
          older: loadMore,
        );
      } else if (_groupHistory &&
          changes == _changes &&
          body['success'] != false &&
          body['messages'] is List &&
          body['disappearAfterSeconds'] == null) {
        _denied = false;
        _storeGroup(
          _diskPage(loaded, live),
          membership,
          older: loadMore,
          hasMore: _groupCursor != null,
        );
      }
      state = state.copyWith(
        messages: merged,
        hasMore: _params.context == ChatContext.group
            ? _groupCursor != null
            : body['hasMore'] == true,
        isLoading: false,
        peer: ChatPeer.parse(body['friend']),
      );
      unawaited(_checkPending());
      final opened = _openPrivateRows(
        loaded,
        (body['messages'] ?? body['data'] ?? const []) as List,
        sent: sent,
      );
      if (sent == null) {
        unawaited(opened);
      } else {
        await opened;
        if (!mounted) return;
      }
      unawaited(_sendNext());
    } catch (e) {
      if (!mounted) return;
      if (loadMore) {
        _olderUnread = true;
      } else {
        _gap = true;
      }
      // Not a friend any more, or no longer in the group: what was kept from
      // the last visit is not theirs to read.
      final shut = e is ApiException && {401, 403, 404}.contains(e.statusCode);
      if (shut) {
        _denied = true;
        _forgetPictures();
        _forgetHistory();
      } else if (local &&
          !loadMore &&
          (e is http.ClientException || e is TimeoutException)) {
        await stored;
        if (!mounted) return;
      }
      state = state.copyWith(
        messages: shut
            ? state.messages.where((m) => m.id.isEmpty).toList()
            : null,
        isLoading: false,
        hasMore: false,
        errorMessage: e.toString(),
      );
      if (_refused(e)) unawaited(_checkMembership());
    } finally {
      _liveReads.remove(live);
      _reactionReads.remove(updates);
      _contentReads.remove(content);
      if (mounted && _catchUpAgain) unawaited(catchUp());
    }
  }

  // ── ONE OLD MESSAGE ─────────────────────────────────────────────────────
  /// Reads further back until the message [id] is here.
  ///
  /// A deleted or disappeared message is not found. It stops after
  /// [_farthestBack] pages, so a wrong id cannot read a whole history.
  Future<FoundMessage> bringIn(String id) async {
    for (var page = 0; ; page++) {
      while (mounted && state.isLoading) {
        await stream.firstWhere((s) => !s.isLoading, orElse: () => state);
      }
      if (!mounted) return FoundMessage.gone;
      final loaded = state.loadedTarget(id);
      if (loaded != null) return loaded;
      if (state.errorMessage != null) return FoundMessage.notRead;
      if (!state.hasMore || page >= _farthestBack) return FoundMessage.gone;
      // Opened a moment ago: the newest page comes first.
      await loadMessages(loadMore: _syncedTo != null);
    }
  }

  static const _farthestBack = 40;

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
    final modeConnection = _connection;
    final changes = _changes;
    final updates = <String, Map<String, List<int>>>{};
    final live = <String>{};
    final membership = _groupMembership();
    if (_direct || membership != null) _liveReads.add(live);
    _reactionReads.add(updates);
    final content = <String, ChatMessage Function(ChatMessage)>{};
    _contentReads.add(content);
    _gap = false;
    try {
      final rows = <ChatMessage>[];
      final rawRows = <dynamic>[];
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
        _readTimer(body);
        final loaded = _parseRows(body, content: content);
        if (page == 1 &&
            modeConnection == _connection &&
            body['success'] != false &&
            (body['messages'] ?? body['data']) is List) {
          _confirmMode(body);
        }
        if (group &&
            changes == _changes &&
            body['success'] != false &&
            body['messages'] is List &&
            body['disappearAfterSeconds'] == null) {
          _storeGroup(
            page == 1 ? _diskPage(loaded, live) : loaded.reversed.toList(),
            membership,
            older: page > 1,
            hasMore: body['nextCursor'] != null,
          );
        }
        _rememberDirect(
          body,
          page == 1 ? _diskPage(loaded, live) : loaded.reversed.toList(),
          changes,
          older: page > 1,
        );
        if (encryptionRequired) {
          rawRows.addAll(
            (body['messages'] ?? body['data'] ?? const []) as List,
          );
        }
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
      // The first page can change while a later page is still in flight.
      _applyContent(rows, content);
      unawaited(_openPrivateRows(rows, rawRows));
      unawaited(_checkPending());
      _syncedThrough(rows);
      _catchUpTries = 0;
      state = state.copyWith(
        messages: _joined(held, rows, updates: updates),
        hasMore: state.hasMore || _olderUnread,
      );
      _olderUnread = false;
      unawaited(_sendNext());
    } catch (e) {
      if (!mounted) return;
      if ((_direct || _groupHistory) &&
          e is ApiException &&
          {401, 403, 404}.contains(e.statusCode)) {
        _denied = true;
        _forgetPictures();
        _forgetHistory();
        _historyEpoch++;
        _syncedTo = null;
        state = state.copyWith(
          messages: state.messages.where((m) => m.id.isEmpty).toList(),
          hasMore: false,
          errorMessage: e.toString(),
        );
        return;
      }
      _syncedTo = from;
      _gap = true;
      if (_refused(e)) unawaited(_checkMembership());
      // The network often answers a moment after the app comes back.
      if (_catchUpTries < 3) {
        _catchUpTimer = Timer(Duration(seconds: 3 << _catchUpTries++), catchUp);
      }
    } finally {
      _catchingUp = false;
      _liveReads.remove(live);
      _reactionReads.remove(updates);
      _contentReads.remove(content);
      if (mounted && _catchUpAgain) unawaited(catchUp());
    }
  }

  void _loseGroupAccess() {
    _denied = true;
    _historyEpoch++;
    _syncedTo = null;
    _forgetPictures();
    _forgetHistory();
    state = state.copyWith(
      noLongerMember: true,
      hasMore: false,
      messages: state.messages.where((m) => m.id.isEmpty).toList(),
    );
  }

  /// Asks the server whether this member is still in the group. Some refusals
  /// do not say which group they are about, so they are only a reason to ask.
  Future<void> _checkMembership() async {
    if (_params.context != ChatContext.group) return;
    try {
      await apiClient.get('/group-chats/${_params.contextId}');
    } on ApiException catch (e) {
      if (mounted && (e.statusCode == 404 || e.statusCode == 403)) {
        _loseGroupAccess();
      }
    } catch (_) {
      // Unknown: nothing to say.
    }
  }

  /// The connection is back: read what it missed.
  void _onReconnected() {
    _catchUpTries = 0;
    unawaited(catchUp());
    unawaited(resumeSending());
  }

  /// [state] now holds everything up to the newest of [rows].
  void _syncedThrough(List<ChatMessage> rows) {
    var newest = _syncedTo ?? DateTime.fromMillisecondsSinceEpoch(0);
    for (final m in rows) {
      if (m.timestamp.isAfter(newest)) newest = m.timestamp;
    }
    _syncedTo = newest;
  }

  void _indexPictures(Iterable<ChatMessage> messages) {
    if (AppConfig.demoMode ||
        _myUserId.isEmpty ||
        !_sameSession ||
        state.noLongerMember) {
      return;
    }
    unawaited(
      ChatPictureIndex.record(
        _myUserId,
        _params.context.name,
        _params.contextId,
        messages,
      ),
    );
  }

  void _applyContent(
    List<ChatMessage> rows,
    Map<String, ChatMessage Function(ChatMessage)> content,
  ) {
    if (content.isEmpty) return;
    for (var i = 0; i < rows.length; i++) {
      final change = content[rows[i].id];
      if (change != null) rows[i] = change(rows[i]);
    }
  }

  List<ChatMessage> _parseRows(
    Map<String, dynamic> body, {
    Map<String, ChatMessage Function(ChatMessage)> content = const {},
  }) {
    final messages = [
      for (final row in (body['messages'] ?? body['data'] ?? []) as List)
        // An incomplete history row must never evict a pending outbox item.
        if (row is Map<String, dynamic> &&
            (row['id']?.toString().trim().isNotEmpty ?? false))
          ChatMessage.fromJson(
            row,
            myUserId: _myUserId,
            initialStatus: MessageStatus.sent,
          ),
    ];
    _observeMode(
      body['encryptionRequired'] == true ||
          body['encryptionPending'] == true ||
          messages.any((m) => m.isEncrypted),
    );
    _applyContent(messages, content);
    _indexPictures(messages);
    return messages;
  }

  /// [held] and the server's [rows] as one list, newest first, each message
  /// once.
  List<ChatMessage> _joined(
    List<ChatMessage> held,
    List<ChatMessage> rows, {
    Map<String, Map<String, List<int>>> updates = const {},
  }) {
    final merged = [...held];
    for (final original in rows) {
      final newer = updates[original.id];
      final row = _withdrawnPrivate.contains(original.id)
          ? original.copyWith(isDeleted: true, clearDecryptedText: true)
          : newer == null
          ? original
          : original.copyWith(reactions: newer);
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
  /// stays the same bubble. A page fetched before a live delivery receipt
  /// can say less than this phone was told.
  ChatMessage _refreshed(ChatMessage held, ChatMessage row) {
    if (held.id.isEmpty) {
      if (row.isMe) _soundConfirmed(held.localId, row.id);
      _cancelAckTimer(held.localId);
      _forget(held.localId);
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
      localFile: held.localFile,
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

  // ── SENDING ─────────────────────────────────────────────────────────────
  // A message shows at once and is kept on the phone until the server confirms
  // it. It goes out over the socket, or over HTTP while there is no socket.
  //   confirmed                      -> sent
  //   refused, or not on the server  -> failed: "Try again" or "Delete"
  //   the server cannot be reached   -> waiting: sent by itself, in order
  // The server does not recognise a repeated message, so nothing is sent a
  // second time before the chat was read to see whether it arrived.
  // Guard every send path before the optimistic bubble and outbox are built.
  // The composer also omits a timed snippet when its source has scrolled away.
  String? _safeSnippet(String? target, String? snippet) {
    if (target == null || target.isEmpty || snippet == null) return null;
    if (state.messages.any(
      (m) =>
          (m.id == target || m.localId == target) &&
          (m.hasQuoteDeadline || m.isDeleted),
    )) {
      return null;
    }
    return snippet;
  }

  Future<void> sendTextMessage(
    String text, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) async {
    if (!canQueueText || text.trim().isEmpty) return;
    final localId = _uuid.v4();
    final disappear = state.disappearAfterSeconds;
    final optimistic = ChatMessage.optimistic(
      localId: localId,
      senderId: _myUserId,
      senderUsername: _ref.read(authProvider).user?.username,
      text: text.trim(),
      replyToId: replyToId,
      replyToText: _safeSnippet(replyToId, replyToText),
      replyToSenderName: replyToSenderName,
      disappearAfterSeconds: disappear,
    );
    _sendNew(optimistic);
    _forgetDraft();

    // ── Async link preview: detect URLs in text, fetch OG metadata ─────────
    _maybeFetchLinkPreview(localId, text.trim());
  }

  /// Queue a separate, unquoted reply without changing the screen's draft.
  /// The outbox must accept the reply before even the first socket attempt.
  Future<bool> queuePreviewReply(String ownerId, String text) async {
    if (encryptionRequired) return false;
    final value = text.trim();
    if (!mounted ||
        value.isEmpty ||
        ownerId != _myUserId ||
        (_params.context != ChatContext.friend &&
            _params.context != ChatContext.group)) {
      return false;
    }
    final timer = state.disappearAfterSeconds;
    bool allowed() {
      if (!mounted ||
          encryptionRequired ||
          AppConfig.demoMode ||
          !_sameSession ||
          _syncedTo == null ||
          _denied ||
          _gap ||
          !_timerKnown ||
          state.disappearAfterSeconds != timer ||
          state.isLoading ||
          state.noLongerMember ||
          state.errorMessage != null) {
        return false;
      }
      final auth = _ref.read(authProvider);
      if (!auth.isAuthenticated ||
          auth.sessionUnconfirmed ||
          auth.user?.id != ownerId) {
        return false;
      }
      if (_direct && _ref.exists(friendProvider)) {
        for (final row in _ref.read(friendProvider).friends) {
          if ((row['friendshipId'] ?? row['id'])?.toString() ==
                  _params.contextId &&
              row['blockedByMe'] == true) {
            return false;
          }
        }
      }
      return true;
    }

    if (!allowed()) return false;
    final localId = _uuid.v4();
    final message = _afterUnsent(
      ChatMessage.optimistic(
        localId: localId,
        senderId: ownerId,
        senderUsername: _ref.read(authProvider).user?.username,
        text: value,
        disappearAfterSeconds: timer,
      ),
    );
    final accepted = await _outbox.enqueueDurably(
      ownerId,
      UnsentMessage(chat: _chatKey, message: message, since: _newestStored),
      stillValid: allowed,
    );
    if (accepted && mounted && _sameSession) {
      // The person sent this from the banner while another page was in
      // front. The durable write is not a delivery. Wait for the same server
      // confirmation as a send from the conversation.
      _rememberSend(localId, preview: true);
      // A chat that was already open has finished its normal restore.
      _mergeUnsent();
      unawaited(_maybeFetchLinkPreview(localId, value));
    }
    return accepted;
  }

  /// Detects URLs in the text and fetches a link preview asynchronously.
  /// Updates the optimistic message in-place when the preview arrives.
  Future<void> _maybeFetchLinkPreview(String localId, String text) async {
    if (!_canSendOrdinary) return;
    final link = firstWebLink(text);
    if (link == null || link.needsCare) return;

    // The same answer the card under the message shows, asked for once.
    final preview = await LinkPreviews.instance.of(link.uri);
    if (!mounted || !_canSendOrdinary || preview == null) return;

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
    if (!_canSendOrdinary) return;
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
    if (encryptionRequired) return;
    final localId = _uuid.v4();
    final hasSize = width != null && height != null && width > 0 && height > 0;
    final kind = MessageKind.values.firstWhere(
      (k) => k.name.toUpperCase() == messageType.toUpperCase(),
      orElse: () => MessageKind.image,
    );
    final optimistic = ChatMessage.optimistic(
      localId: localId,
      senderId: _myUserId,
      senderUsername: _ref.read(authProvider).user?.username,
      text: caption ?? '',
      kind: kind,
      replyToId: replyToId,
      replyToText: _safeSnippet(replyToId, replyToText),
      replyToSenderName: replyToSenderName,
      mediaUrl: mediaUrl,
      mediaType: mediaType,
      mediaDuration: duration,
      waveformPeaks: waveformPeaks,
      mediaMimeType: mimeType,
      mediaSize: size,
      linkPreview: linkPreview,
      metadata: hasSize
          ? {
              'media': {'width': width, 'height': height},
            }
          : null,
      disappearAfterSeconds: state.disappearAfterSeconds,
    );
    _sendNew(optimistic);
  }

  /// Sends a photo, video, voice note or document from this phone. Its bubble
  /// shows at once from the phone's own copy, which is kept until the server
  /// has confirmed the message.
  Future<void> sendFile(
    ChatFileToSend file, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) async {
    if (encryptionRequired) return;
    if (!_sameSession) return;
    final localId = _uuid.v4();
    final since = _newestStored;
    final quotes = replyToId != null && replyToId.isNotEmpty;
    final hasSize = (file.width ?? 0) > 0 && (file.height ?? 0) > 0;
    final written = ChatMessage.optimistic(
      localId: localId,
      senderId: _myUserId,
      senderUsername: _ref.read(authProvider).user?.username,
      text: file.caption ?? '',
      kind: file.kind,
      replyToId: quotes ? replyToId : null,
      replyToText: _safeSnippet(replyToId, replyToText),
      replyToSenderName: quotes ? replyToSenderName : null,
      localFile: file.path,
      mediaType: file.kind.name,
      mediaMimeType: file.mimeType,
      mediaSize: file.size,
      mediaDuration: file.duration,
      waveformPeaks: file.waveformPeaks,
      metadata: hasSize
          ? {
              'media': {'width': file.width, 'height': file.height},
            }
          : null,
      disappearAfterSeconds: state.disappearAfterSeconds,
    );
    final kept = AppConfig.demoMode
        ? null
        : await _files.keep(localId, file.path);
    if (!_sameSession) return;
    final message = kept == null ? written : written.copyWith(localFile: kept);
    if (mounted) return _sendNew(message);
    // The chat was closed in that moment. The outbox sends it all the same.
    await _outbox.save(
      _myUserId,
      UnsentMessage(chat: _chatKey, message: message, since: since),
    );
  }

  // ── STICKERS ────────────────────────────────────────────────────────────
  /// Sends one of the app's own stickers. Returns false, and sends nothing,
  /// where stickers do not belong or when the picture is not one of ours.
  bool sendSticker(
    String assetPath, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) {
    if (!mounted ||
        encryptionRequired ||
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
      replyToText: _safeSnippet(replyToId, replyToText),
      replyToSenderName: quotes ? replyToSenderName : null,
      disappearAfterSeconds: state.disappearAfterSeconds,
    );
    _sendNew(sticker);
    return true;
  }

  // ── THE OUTBOX ──────────────────────────────────────────────────────────
  String get _chatKey => '${_params.context.name}:${_params.contextId}';

  bool _hasStatus(String localId, MessageStatus status) =>
      mounted &&
      _sameSession &&
      state.messages.any((m) => m.localId == localId && m.status == status);

  bool _isPending(String localId) => _hasStatus(localId, MessageStatus.sending);

  bool _isWaiting(String localId) => _hasStatus(localId, MessageStatus.waiting);

  bool _isUnsent(String localId) =>
      mounted &&
      state.messages.any((m) => m.localId == localId && m.id.isEmpty);

  /// The oldest message that waits and may be tried now.
  ChatMessage? get _nextWaiting => state.messages
      .where(
        (m) =>
            m.status == MessageStatus.waiting &&
            !_resting.containsKey(m.localId),
      )
      .lastOrNull;

  /// Why the server refused this message, when it said so.
  String? failureReason(String localId) => _unsent[localId]?.reason;

  /// The demo's server confirms at once and its account is not a real one.
  Future<void> _keep(UnsentMessage unsent) =>
      AppConfig.demoMode || !_sameSession
      ? Future.value()
      : _outbox.save(_myUserId, unsent);

  final _audibleSends = <String, ({DateTime at, bool preview})>{};

  bool get _canCue => _cueAllowed(preview: false);

  // Archive only changes where a thread appears. Muting is the separate
  // choice to suppress sound, including while this chat is on screen.
  bool _cueAllowed({required bool preview, bool reaction = false}) {
    if (!mounted || _denied || !_sameSession || state.noLongerMember) {
      return false;
    }
    final auth = _ref.read(authProvider);
    if (auth.user?.id != _myUserId ||
        (preview && (!auth.isAuthenticated || auth.sessionUnconfirmed)) ||
        (!preview &&
            !OpenConversations.isInFront(_chatKey) &&
            !(reaction && OpenConversations.hasReactionMenu(_chatKey)))) {
      return false;
    }
    if (_direct && _ref.exists(friendProvider)) {
      for (final row in _ref.read(friendProvider).friends) {
        if ((row['friendshipId'] ?? row['id'])?.toString() ==
            _params.contextId) {
          return row['muted'] != true && row['blockedByMe'] != true;
        }
      }
    }
    if (_params.context == ChatContext.group &&
        _ref.exists(groupListProvider)) {
      final group = _ref
          .read(groupListProvider)
          .valueOrNull
          ?.where((g) => g.id == _params.contextId)
          .firstOrNull;
      if (group != null) return !group.muted;
    }
    return true;
  }

  // Do not play a burst for a restored outbox or a late reconnect.
  void _rememberSend(String localId, {bool preview = false}) {
    if (_cueAllowed(preview: preview)) {
      _audibleSends[localId] = (
        at: ChatSounds.waiting(ChatCue.sent),
        preview: preview,
      );
    } else if (_sameSession) {
      ChatSounds.note(ChatCue.sent, CueOutcome.quietChat);
    }
  }

  void _soundConfirmed(String localId, String id) {
    final sent = _audibleSends.remove(localId);
    if (sent == null || !_sameSession) return;
    if (DateTime.now().difference(sent.at).abs() >=
        const Duration(seconds: 30)) {
      ChatSounds.note(ChatCue.sent, CueOutcome.delayed);
    } else if (!_cueAllowed(preview: sent.preview)) {
      ChatSounds.note(ChatCue.sent, CueOutcome.quietChat);
    } else {
      ChatSounds.sent(threadKey: _chatKey, messageId: id, attempt: sent.at);
    }
  }

  void _forget(String localId) {
    _audibleSends.remove(localId);
    _held.remove(localId)?.cancel();
    _resting.remove(localId)?.cancel();
    _restTries.remove(localId);
    _sentOn.remove(localId);
    if (_unsent.remove(localId) == null) return;
    unawaited(_outbox.remove(_myUserId, localId));
  }

  /// Shows again what was written here before the app was closed.
  Future<void> _restoreUnsent() async {
    if (AppConfig.demoMode) return;
    final loading = _outbox.open(_myUserId);
    _outboxGeneration = _outbox.generation;
    await loading;
    if (!mounted || !_sameSession) return;
    if (_outbox.waitingForStorage) _outbox.addListener(_afterUnlock);
    _mergeUnsent();
  }

  // A visible conversation may already have new messages when storage
  // becomes readable. Merge once without opening a second sender.
  void _afterUnlock() {
    if (_outbox.waitingForStorage) return;
    _outbox.removeListener(_afterUnlock);
    if (mounted && _sameSession) _mergeUnsent();
  }

  void _mergeUnsent() {
    final restored = <ChatMessage>[];
    for (final unsent in _outbox.items) {
      final localId = unsent.localId;
      if (unsent.chat != _chatKey || _unsent.containsKey(localId)) continue;
      if (state.messages.any(
        (m) => m.isMe && m.id.isNotEmpty && m.localId == localId,
      )) {
        // The history says it arrived.
        unawaited(_outbox.remove(_myUserId, localId));
        continue;
      }
      _unsent[localId] = unsent;
      restored.add(
        unsent.message.copyWith(
          status: unsent.failed ? MessageStatus.failed : MessageStatus.waiting,
        ),
      );
    }
    if (restored.isEmpty) return;
    state = state.copyWith(messages: _joined(state.messages, restored));
    unawaited(_sendNext());
  }

  /// The newest thing the server is known to have. With nothing known, the
  /// phone's own clock less a margin.
  DateTime get _newestStored =>
      state.messages.where((m) => m.id.isNotEmpty).firstOrNull?.timestamp ??
      _syncedTo ??
      DateTime.now().subtract(const Duration(minutes: 2));

  /// [message] with a time after every unsent one before it. The order they
  /// are shown and sent in rests on it, and the phone's clock can give the
  /// same time twice or be set back.
  ChatMessage _afterUnsent(ChatMessage message) {
    var time = message.timestamp;
    for (final m in state.messages) {
      if (m.id.isEmpty && !time.isAfter(m.timestamp)) {
        time = m.timestamp.add(const Duration(milliseconds: 1));
      }
    }
    return message.copyWith(timestamp: time);
  }

  /// Shows [written], keeps it, and sends it after any older one that waits.
  void _sendNew(ChatMessage written) {
    if (encryptionRequired) return;
    if (!_sameSession) return;
    _rememberSend(written.localId);
    final message = _afterUnsent(written);
    final unsent = _unsent[message.localId] = UnsentMessage(
      chat: _chatKey,
      message: message,
      since: _newestStored,
    );
    final queued = !_canSendOrdinary || _resuming || _nextWaiting != null;
    state = state.copyWith(
      messages: [
        queued ? message.copyWith(status: MessageStatus.waiting) : message,
        ...state.messages,
      ],
    );
    if (queued) {
      unawaited(_keep(unsent));
      unawaited(_sendNext());
    } else {
      _deliver(unsent);
    }
  }

  /// "Try again": it takes its place among the waiting messages.
  void retryMessage(String localId) {
    final unsent = _unsent[localId];
    if (unsent == null || !_isUnsent(localId) || _isPending(localId)) return;
    _rememberSend(localId);
    _resting.remove(localId)?.cancel();
    _restTries.remove(localId);
    if (unsent.failed) {
      unsent
        ..failed = false
        ..reason = null;
      _sentOn.remove(localId);
      unawaited(_keep(unsent));
      _markWaiting(localId);
    }
    unawaited(_sendNext());
  }

  /// "Delete" on a message the server never confirmed. Only this phone
  /// forgets it. One that is on its way has to be settled first, unless only
  /// its file is.
  void discardMessage(String localId) {
    if (!_isUnsent(localId)) return;
    final message = _unsent[localId]?.message;
    if (_isPending(localId) && message?.needsUpload != true) return;
    _files.stop(localId);
    final file = message?.localFile;
    if (file != null) unawaited(_files.drop(file));
    _forget(localId);
    state = state.copyWith(
      messages: state.messages.where((m) => m.localId != localId).toList(),
    );
  }

  /// The server may be within reach again: everything that waits is tried now.
  Future<void> resumeSending() {
    for (final timer in _resting.values) {
      timer.cancel();
    }
    _resting.clear();
    return _sendNext();
  }

  /// Sends the waiting messages, oldest first, each one settled before the
  /// next. Stops at the first that cannot leave, and tries again later. A
  /// file goes up on its own time and does not hold back the words behind it.
  Future<void> _sendNext() async {
    if (!mounted) return;
    if (encryptionRequired) {
      _stopPlainOutbox();
      return;
    }
    if (!_canSendOrdinary) return;
    if (!mounted || !_sameSession) return;
    if (_resuming) {
      _resumeAgain = true;
      return;
    }
    if (_nextWaiting == null) return;
    _resumeTimer?.cancel();
    _resuming = true;
    var stopped = false;
    try {
      do {
        _resumeAgain = false;
        stopped = false;
        while (mounted && _sameSession && !stopped) {
          final next = _nextWaiting;
          if (next == null) break;
          stopped = !await _sendWaiting(next.localId);
        }
      } while (mounted && stopped && _resumeAgain);
    } finally {
      _resuming = false;
    }
    if (!mounted || !_sameSession) return;
    if (!stopped) {
      _resumeTries = 0;
      // One written after the last look at the list.
      if (_nextWaiting != null) unawaited(_sendNext());
      return;
    }
    final wait = _resumeTries < 4 ? 5 << _resumeTries++ : 60;
    _resumeTimer = Timer(Duration(seconds: wait), _sendNext);
  }

  /// False when neither this message nor the ones behind it can leave now.
  Future<bool> _sendWaiting(String localId) async {
    if (!_canSendOrdinary) return false;
    final unsent = _unsent[localId];
    if (unsent == null) return false;
    if (unsent.message.needsUpload) {
      _setStatus(localId, MessageStatus.sending);
      _deliver(unsent);
      return true;
    }
    if (unsent.tried) {
      final bool? stored;
      try {
        stored = await _findStoredMessage(localId);
      } catch (e) {
        if (!mounted || !_refused(e)) return false;
        _markFailed(localId, reason: cannotContactText(e));
        return true;
      }
      if (!mounted) return false;
      if (!_isWaiting(localId)) return true;
      if (stored == null) {
        _markFailed(localId);
        return true;
      }
      if (_held.containsKey(localId)) return false;
    }
    if (!_canSendOrdinary) return false;
    if (!_socketOpen && !_canPost(unsent.message)) return false;
    unsent.tried = true;
    await _keep(unsent);
    if (!mounted) return false;
    if (!_isWaiting(localId)) return true;
    _setStatus(localId, MessageStatus.sending);
    _deliver(unsent);
    await _untilSettled(localId);
    return !_isWaiting(localId);
  }

  Future<void> _untilSettled(String localId) async {
    bool settled(PremiumChatState s) => !s.messages.any(
      (m) => m.localId == localId && m.status == MessageStatus.sending,
    );
    if (settled(state)) return;
    try {
      await stream.firstWhere(settled);
    } on StateError {
      // The chat was closed first.
    }
  }

  // ── ONE ATTEMPT ─────────────────────────────────────────────────────────
  /// Ticket messages are written over HTTP only. An event given to a
  /// disconnected socket waits in its buffer and goes out later, unseen, so
  /// the socket is used only while it is connected.
  bool get _socketOpen =>
      _params.context != ChatContext.ticket &&
      (SocketService.instance.rawSocket?.connected ?? false);

  /// The HTTP routes keep no disappearing timer: the message would stay in
  /// the other person's chat for good. It waits for the socket instead.
  bool _canPost(ChatMessage m) =>
      _httpSendEndpoint() != null &&
      (AppConfig.demoMode || m.disappearAfterSeconds == null);

  /// Sends [unsent] by one route, once. The caller knows it is not on the
  /// server.
  void _deliver(UnsentMessage unsent) {
    if (!_canSendOrdinary) return;
    if (!_sameSession) return;
    final localId = unsent.localId;
    if (unsent.message.needsUpload) {
      unawaited(_keep(unsent));
      _uploads = _uploads.then((_) => _upload(unsent)).catchError((_) {});
      return;
    }
    unsent.tried = true;
    if (_socketOpen) {
      unawaited(_keep(unsent));
      final group = _params.context == ChatContext.group;
      SocketService.instance.rawSocket!.emit(
        switch (_params.context) {
          ChatContext.group => 'send_group_message',
          ChatContext.trade => 'send_trade_message',
          _ => 'send_friend_message_v2',
        },
        {
          ..._fieldsOf(unsent.message),
          'localId': localId,
          'senderId': _myUserId,
          'messageType': _wireType(unsent.message),
          if (group) ...{
            'groupId': _params.contextId,
            'type': _wireType(unsent.message),
          } else if (_params.context == ChatContext.trade)
            'tradeId': _params.contextId
          else ...{
            'friendshipId': _params.contextId,
            'tempId': localId,
          },
        },
      );
      _sentOn[localId] = _connection;
      _cancelAckTimer(localId);
      _ackTimers[localId] = Timer(_ackTimeout, () {
        _ackTimers.remove(localId);
        _settleMessage(localId);
      });
      return;
    }
    if (!_canPost(unsent.message)) {
      unawaited(_keep(unsent));
      _markWaiting(localId);
      unawaited(_sendNext());
      return;
    }
    unsent.viaHttp = true;
    unawaited(_post(unsent));
  }

  /// Files go up one after the other, so pictures arrive in the order they
  /// were chosen and a slow connection carries one thing at a time.
  Future<void> _uploads = Future.value();

  /// Files whose upload broke off, and when each is tried again.
  final Map<String, Timer> _resting = {};
  final Map<String, int> _restTries = {};

  /// Puts the message's file on the server, then sends the message itself.
  Future<void> _upload(UnsentMessage unsent) async {
    if (!_canSendOrdinary) return;
    final localId = unsent.localId;
    // Deleted, or the account closed, while it waited its turn.
    if (!_isPending(localId)) return;
    final ChatMediaUploadResult sent;
    try {
      sent = AppConfig.demoMode
          ? ChatMediaUploadResult(url: '/demo/$localId')
          : await _files.send(unsent.message);
    } catch (e) {
      if (!_isPending(localId)) return;
      if (_uploadIsRefused(e)) {
        _markFailed(localId, reason: _uploadRefusal(e));
      } else {
        final tries = _restTries.update(
          localId,
          (n) => n + 1,
          ifAbsent: () => 0,
        );
        _resting[localId] = Timer(
          Duration(seconds: tries < 4 ? 5 << tries : 60),
          () {
            _resting.remove(localId);
            _sendNext();
          },
        );
        _markWaiting(localId);
        unawaited(_sendNext());
      }
      return;
    }
    if (!_isPending(localId)) return;
    ChatMessage uploaded(ChatMessage m) => m.copyWith(
      mediaUrl: sent.url,
      mediaMimeType: sent.mimeType,
      mediaSize: sent.size,
      mediaDuration: sent.duration,
      waveformPeaks: sent.waveformPeaks,
      metadata:
          m.mediaDimensions == null && sent.width != null && sent.height != null
          ? {
              ...?m.metadata,
              'media': {'width': sent.width, 'height': sent.height},
            }
          : null,
    );
    unsent.message = uploaded(unsent.message);
    _updateMessage(localId, uploaded);
    _deliver(unsent);
  }

  /// Trying the same file again by itself would end the same way.
  static bool _uploadIsRefused(Object e) =>
      e is ChatFileGone ||
      e is FormatException ||
      e is ChatMediaUploadException ||
      e is ApiException &&
          e.statusCode >= 400 &&
          !const {401, 408, 429, 502, 503, 504}.contains(e.statusCode);

  static String? _uploadRefusal(Object e) => switch (e) {
    ChatFileGone() => 'The file is not on this phone any more.',
    ApiException(statusCode: 413) => 'The file is too big.',
    ApiException(:final statusCode, :final message)
        when statusCode < 500 && message.trim().isNotEmpty =>
      message,
    _ => null,
  };

  /// The server's name for the message's kind. A text whose link has a
  /// preview is still a text.
  static String _wireType(ChatMessage m) =>
      m.kind == MessageKind.link && m.mediaUrl == null
      ? 'TEXT'
      : m.kind.name.toUpperCase();

  /// What a message carries on every route, by the socket's names.
  Map<String, dynamic> _fieldsOf(ChatMessage m) {
    final sticker = m.kind == MessageKind.sticker;
    final size = m.mediaDimensions;
    return {
      'content': m.text,
      if (sticker) 'stickerAssetPath': m.stickerAssetPath,
      if (sticker) 'stickerIsAnimated': m.isAnimatedSticker,
      if (m.replyToId != null) 'replyToId': m.replyToId,
      if (_safeSnippet(m.replyToId, m.replyToText) case final snippet?)
        'replyToText': snippet,
      if (m.replyToSenderName != null) 'replyToSenderName': m.replyToSenderName,
      if (m.mediaUrl != null) 'mediaUrl': m.mediaUrl,
      if (m.mediaType != null) 'mediaType': m.mediaType,
      if (m.mediaMimeType != null) 'mediaMimeType': m.mediaMimeType,
      if (m.mediaSize != null) 'mediaSize': m.mediaSize,
      if (m.mediaDuration != null) 'mediaDuration': m.mediaDuration,
      if (m.waveformPeaks != null) 'mediaWaveformPeaks': m.waveformPeaks,
      if (m.linkPreview != null) 'linkPreview': m.linkPreview,
      if (size != null) 'mediaWidth': size.width,
      if (size != null) 'mediaHeight': size.height,
      if (m.disappearAfterSeconds != null)
        'disappearAfterSeconds': m.disappearAfterSeconds,
    };
  }

  /// The group route takes the attachment as one `media` object.
  Map<String, dynamic> _httpBodyOf(ChatMessage m) {
    final fields = _fieldsOf(m);
    if (_params.context != ChatContext.group) {
      final type = _params.context == ChatContext.ticket
          ? 'type'
          : 'messageType';
      return {...fields, type: _wireType(m), 'localId': m.localId};
    }
    const media = {
      'mediaUrl': 'url',
      'mediaType': 'type',
      'mediaMimeType': 'mimeType',
      'mediaSize': 'size',
      'mediaDuration': 'duration',
      'mediaWaveformPeaks': 'waveformPeaks',
      'linkPreview': 'linkPreview',
      'mediaWidth': 'width',
      'mediaHeight': 'height',
    };
    return {
      for (final field in fields.entries)
        if (!media.containsKey(field.key)) field.key: field.value,
      if (m.mediaUrl != null)
        'media': {
          for (final field in fields.entries)
            if (media.containsKey(field.key)) media[field.key]!: field.value,
        },
      'type': _wireType(m),
      'localId': m.localId,
    };
  }

  Future<void> _post(UnsentMessage unsent) async {
    if (!_canSendOrdinary) return;
    final localId = unsent.localId;
    // The phone has to know of this attempt before the server can.
    await _keep(unsent);
    if (!mounted || !_sameSession) return;
    if (!_canSendOrdinary) {
      if (!encryptionRequired) _markWaiting(localId);
      return;
    }
    try {
      final res = await apiClient.post(
        _httpSendEndpoint()!,
        _httpBodyOf(unsent.message),
      );
      final decoded = jsonDecode(res.body);
      final saved = decoded is Map ? decoded['message'] : null;
      final id = saved is Map ? saved['id']?.toString() ?? '' : '';
      if (id.isEmpty) throw const FormatException('no message id');
      if (!mounted) return;
      _confirmSent(
        localId,
        id,
        _serverTime(saved['createdAt']),
        metadata: saved['metadata'],
      );
      if (AppConfig.demoMode) _playDemoPeer(localId);
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.code == 'E2EE_REQUIRED') _observeMode(true);
      // A refusal is final. Any other fault may have come after the message
      // was stored.
      if (_refused(e)) {
        _markFailed(localId, reason: cannotContactText(e));
      } else {
        await _settleMessage(localId);
      }
    }
  }

  static bool _refused(Object e) =>
      e is ApiException &&
      e.statusCode >= 400 &&
      e.statusCode < 500 &&
      e.statusCode != 408;

  // ── DID IT ARRIVE? ──────────────────────────────────────────────────────
  /// No answer came: read the chat to learn whether the server has it.
  Future<void> _settleMessage(String localId) async {
    if (!_isPending(localId)) return;
    final sentOn = _sentOn[localId];
    try {
      final stored = await _findStoredMessage(localId);
      if (stored == true || !_isPending(localId)) return;
      // It went down with a connection that has ended: send it again.
      if (stored == false && sentOn != null && sentOn != _connection) {
        _markWaiting(localId);
        unawaited(_sendNext());
        return;
      }
      _markFailed(localId);
    } catch (e) {
      if (!_isPending(localId)) return;
      if (_refused(e)) {
        _markFailed(localId, reason: cannotContactText(e));
        return;
      }
      if (sentOn == _connection) {
        _held[localId]?.cancel();
        _held[localId] = Timer(_holdTime, () {
          _held.remove(localId);
          _sendNext();
        });
      }
      _markWaiting(localId);
      unawaited(_sendNext());
    }
  }

  /// Whatever the old connection carried has arrived or is lost.
  void _connectionEnded() {
    _connection++;
    final refreshSearch = mounted && _direct && _modeKnown && !_privateOnly;
    _modeKnown = false;
    if (refreshSearch) state = state.copyWith();
    for (final timer in _held.values) {
      timer.cancel();
    }
    _held.clear();
  }

  /// Looks for the message in what the server stored since it was written and
  /// confirms it when it is there. Null when that cannot be told. Throws when
  /// the chat cannot be read, which is not the same as "not there".
  Future<bool?> _findStoredMessage(String localId) async {
    final group = _params.context == ChatContext.group;
    final paged = group || _params.context == ChatContext.friend;
    var unsure = false;
    String? cursor;
    for (var page = 1; page <= 20; page++) {
      final res = await apiClient.get(
        paged ? _pageEndpoint(page, cursor) : _messagesEndpoint(),
      );
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if ((body['messages'] ?? body['data']) is! List) {
        throw const FormatException('no messages');
      }
      if (!mounted) return null;
      final unsent = _unsent[localId];
      if (unsent == null) return _isUnsent(localId) ? null : true;

      final rows = _parseRows(body);
      final mine = rows.where((m) => m.isMe && m.id.isNotEmpty);
      var found = mine.where((m) => m.localId == localId).firstOrNull;
      if (found == null && unsent.viaHttp) {
        // The HTTP routes do not keep the localId, so the row is known by
        // saying the same thing, being new since the message was written, and
        // being no other bubble's.
        found = mine
            .where(
              (m) =>
                  m.localId == m.id &&
                  m.timestamp.isAfter(unsent.since) &&
                  _saysTheSame(m, unsent.message) &&
                  !state.messages.any((o) => o.id == m.id && o.localId != m.id),
            )
            .firstOrNull;
        // An identical message still on its way may be the one it belongs to.
        if (found != null && _twinOnItsWay(unsent)) {
          unsure = true;
          found = null;
        }
      }
      if (found != null) {
        _confirmSent(
          localId,
          found.id,
          found.timestamp,
          metadata: found.metadata,
        );
        return true;
      }
      cursor = body['nextCursor']?.toString();
      final more = group ? cursor != null : body['hasMore'] == true;
      if (!paged ||
          !more ||
          rows.any((m) => !m.timestamp.isAfter(unsent.since))) {
        return unsure ? null : false;
      }
    }
    return null;
  }

  bool _twinOnItsWay(UnsentMessage unsent) => _unsent.values.any(
    (other) =>
        other.localId != unsent.localId &&
        other.viaHttp &&
        _isPending(other.localId) &&
        _saysTheSame(other.message, unsent.message),
  );

  static bool _saysTheSame(ChatMessage a, ChatMessage b) =>
      _wireType(a) == _wireType(b) &&
      a.text.trim() == b.text.trim() &&
      a.mediaUrl == b.mediaUrl &&
      a.stickerAssetPath == b.stickerAssetPath;

  static DateTime _serverTime(Object? raw) =>
      DateTime.tryParse(raw?.toString() ?? '')?.toLocal() ?? DateTime.now();

  /// The server has the message as [serverId]. An HTTP send comes back to its
  /// sender in the friend room without a localId, so an echo that got here
  /// first is dropped: one message, one bubble.
  void _confirmSent(
    String localId,
    String serverId,
    DateTime at, {
    Object? metadata,
  }) {
    if (serverId.trim().isEmpty) return;
    _soundConfirmed(localId, serverId);
    _cancelAckTimer(localId);
    _forget(localId);
    final pending = state.messages
        .where((m) => m.isMe && m.localId == localId)
        .firstOrNull;
    // An acknowledgement can be replayed after reconnect. Once assigned,
    // the server identity and the disappearance deadline must stay stable.
    if (pending == null || pending.id.isNotEmpty) return;
    var confirmed = _withBindings(
      pending.upgradeWithAck(serverId, at),
      metadata,
    );
    // A keyless echo may have been edited, reacted to or removed on another
    // device before the acknowledgement arrives. Keep its authoritative
    // state and the local bubble identity together in one update.
    for (final echo in state.messages) {
      if (echo.isMe && echo.id == serverId) {
        // Some socket echoes omit the timer or attachment information.
        // Preserve the original send fields when the echo is sparse.
        confirmed = confirmed.copyWith(
          status:
              echo.status == MessageStatus.read ||
                  echo.status == MessageStatus.delivered
              ? echo.status
              : confirmed.status,
          text: echo.isEdited || echo.isDeleted ? echo.text : confirmed.text,
          isDeleted: echo.isDeleted,
          isEdited: echo.isEdited,
          reactions: echo.reactions,
          expiresAt: echo.expiresAt,
          metadata: echo.metadata == null
              ? null
              : {...?confirmed.metadata, ...?echo.metadata},
        );
        break;
      }
    }
    state = state.copyWith(
      messages: [
        for (final message in state.messages)
          if (identical(message, pending))
            confirmed
          else if (!message.isMe || message.id != serverId)
            message,
      ],
    );
    _deliveredDuringRead(confirmed.id);
    if (_groupHistory) {
      _storeGroup([confirmed], _groupMembership(), prepend: true);
    }
    final peer = _verifiedPeer;
    if (_direct &&
        _sameSession &&
        !_denied &&
        !_privateOnly &&
        !_privatePending &&
        state.disappearAfterSeconds == null &&
        peer != null &&
        peer == _knownPeer() &&
        !confirmed.isDeleted) {
      _storeDirect(peer, [confirmed], prepend: true);
    }
    final preview = _previewsToStore.remove(localId);
    if (preview != null && !confirmed.isDeleted && !confirmed.isEdited) {
      unawaited(_persistLinkPreview(localId, preview));
    }
  }

  void _cancelAckTimer(String localId) {
    _ackTimers[localId]?.cancel();
    _ackTimers.remove(localId);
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

  // ── SOCKET SUBSCRIPTIONS ────────────────────────────────────────────────
  ChatMessage _withBindings(
    ChatMessage row,
    Object? metadata, {
    bool edited = false,
  }) {
    if (_params.context != ChatContext.group ||
        row.isDeleted ||
        row.isEncrypted) {
      return row;
    }
    if (metadata is Map && metadata.containsKey('mentionsV1')) {
      return row.copyWith(
        metadata: {...?row.metadata, 'mentionsV1': metadata['mentionsV1']},
      );
    }
    if (edited && row.metadata?.containsKey('mentionsV1') == true) {
      return row.copyWith(metadata: {...?row.metadata, 'mentionsV1': const []});
    }
    return row;
  }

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
      _confirmSent(
        localId,
        serverId,
        _serverTime(data['createdAt']),
        metadata: data['metadata'],
      );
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
      if (data['context'] != null && data['context'] != _params.context.name) {
        return;
      }
      if (data['friendshipId'] != null &&
          data['friendshipId'] != _params.contextId) {
        return;
      }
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
      if (data['reason'] == 'E2EE_REQUIRED' && _unsent.containsKey(localId)) {
        _observeMode(true);
      }
      // The server may also report a fault after it stored and confirmed the
      // message (a push that failed). That message was sent.
      if (state.messages.any((m) => m.localId == localId && m.id.isNotEmpty)) {
        return;
      }
      _cancelAckTimer(localId);
      _markFailed(
        localId,
        reason: data['reason'] == kCannotContactCode
            ? kCannotContactMessage
            : null,
      );
    });

    // The word of a server that answers a refused edit with an event only.
    _onSocket('edit_error', (data) {
      if (data is! Map) return;
      final id = data['messageId']?.toString() ?? '';
      if (!state.messages.any((m) => m.id.isNotEmpty && m.id == id)) return;
      final reason = data['reason']?.toString() ?? 'failed';
      if (!_settleAct(('edit_message', id), reason: reason)) {
        _notices.add(_actRefused('edit_message', reason));
      }
    });

    if (_params.context == ChatContext.group) {
      _onSocket('group_error', (data) {
        if (data is! Map || data['reason'] != 'not_member') return;
        final localId = data['localId']?.toString() ?? '';
        if (localId.isNotEmpty) {
          if (!_unsent.containsKey(localId)) return;
          _cancelAckTimer(localId);
          _markFailed(localId, reason: kNoLongerInGroup);
        }
        unawaited(_checkMembership());
      });
      _onSocket('group_changed', (data) {
        if (data is! Map || data['groupId']?.toString() != _params.contextId) {
          return;
        }
        final member = data['member'] != false;
        if (member != state.noLongerMember) return;
        if (!member) {
          _loseGroupAccess();
          return;
        }
        state = state.copyWith(noLongerMember: !member);
        // Added back: the room was left, and messages were missed.
        if (member) {
          _leaveRoom();
          _joinRoom();
          unawaited(catchUp());
        }
      });
    }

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
        if (incoming.id.trim().isEmpty ||
            _withdrawnPrivate.contains(incoming.id) ||
            state.messages.any((m) => m.id == incoming.id)) {
          return;
        }
        _observeMode(incoming.isEncrypted);
        // De-dupe: if we already have this localId (our own optimistic echo), skip
        final localId = incoming.localId;
        if (localId.isNotEmpty &&
            state.messages.any((m) => m.localId == localId)) {
          // The server's own copy says as much as its acknowledgement.
          if (incoming.isMe && _unsent.containsKey(localId)) {
            _confirmSent(
              localId,
              incoming.id,
              incoming.timestamp,
              metadata: incoming.metadata,
            );
          }
          return;
        }
        if (!_gap && _syncedTo != null) _syncedThrough([incoming]);
        _deliveredDuringRead(incoming.id);
        if (_groupHistory) {
          _storeGroup([incoming], _groupMembership(), prepend: true);
        }
        _indexPictures([incoming]);
        if (incoming.isEncrypted) {
          unawaited(
            _openPrivateRows([incoming], [Map<String, dynamic>.from(data)]),
          );
        }
        state = state.copyWith(messages: [incoming, ...state.messages]);
        if (!incoming.isMe &&
            incoming.senderId.isNotEmpty &&
            incoming.kind != MessageKind.system &&
            !incoming.isDeleted &&
            !incoming.isExpired &&
            _canCue) {
          ChatSounds.incoming(messageId: incoming.id, threadKey: _chatKey);
        }
        if (_direct &&
            _sameSession &&
            !_denied &&
            state.disappearAfterSeconds == null &&
            incoming.senderId == _verifiedPeer &&
            incoming.senderId == _knownPeer()) {
          _storeDirect(incoming.senderId, [incoming], prepend: true);
        }
        // Auto-mark as read if this is our own chat screen. A friend chat
        // and a group are marked by their screen instead, which knows
        // whether the message was really seen.
        if (_params.context != ChatContext.group &&
            _params.context != ChatContext.friend) {
          _markRead();
        }
      });
    }

    _onSocket('disconnect', (_) {
      _gap = true;
      _connectionEnded();
    });

    // A mark sent just before the connection dropped may be lost. Forget it and
    // refresh, so the group screen checks again what is on show.
    if (_params.context == ChatContext.group) {
      _onSocket('connect', (_) {
        _groupReadUpTo = null;
        state = state.copyWith();
      });
    }
    _onSocket('connect', (_) => _onReconnected());

    // reaction_updated
    _onSocket('reaction_updated', (data) {
      if (data is! Map) return;
      final msgId = data['messageId']?.toString() ?? '';
      if (msgId.isEmpty ||
          (data['context'] != null &&
              data['context'] != _params.context.name)) {
        return;
      }
      final snapshot = ChatMessage.parseReactions(data['reactions']);
      if (snapshot == null) return;
      for (final updates in _reactionReads) {
        updates[msgId] = snapshot;
      }
      final index = state.messages.indexWhere((m) => m.id == msgId);
      if (index < 0) return;
      final messages = [...state.messages];
      final previous = messages[index];
      // A room update may be the only confirmation that reaches this
      // device. Only settle a reaction that this session actually added.
      final me = int.tryParse(_myUserId);
      if (me != null && !previous.isDeleted && !previous.isExpired) {
        for (final entry in snapshot.entries) {
          final key = ('react_to_message', '$msgId ${entry.key}');
          if (_acts[key]?.addingReaction == true &&
              entry.value.contains(me) &&
              !(previous.reactions[entry.key]?.contains(me) ?? false) &&
              _settleAct(key)) {
            _playMyReaction();
          }
        }
      }
      if (previous.isMe &&
          !previous.isDeleted &&
          !previous.isExpired &&
          _canCue &&
          snapshot.entries.any(
            (entry) => entry.value.any(
              (id) =>
                  id.toString() != _myUserId &&
                  !(previous.reactions[entry.key]?.contains(id) ?? false),
            ),
          )) {
        ChatSounds.reaction();
      }
      messages[index] = previous.copyWith(reactions: snapshot);
      state = state.copyWith(messages: messages);
    });

    // message_edited
    _onSocket('message_edited', (data) {
      if (data is! Map || !_params.acceptsTyping(data)) return;
      final msgId = data['messageId']?.toString() ?? '';
      final newTxt = data['newContent']?.toString() ?? '';
      final key = ('edit_message', msgId);
      if (_acts[key]?.editText == newTxt) _settleAct(key);
      _confirmedContent(msgId, text: newTxt, metadata: data['metadata']);
    });

    // message_deleted
    _onSocket('message_deleted', (data) {
      if (data is! Map || !_params.acceptsTyping(data)) return;
      final msgId = data['messageId']?.toString() ?? '';
      if (msgId.isNotEmpty && encryptionRequired && canReviewEncryption) {
        unawaited(_erasePrivate({msgId}));
      }
      _confirmedContent(msgId);
    });

    // chat_timer_changed — somebody in the chat set how long messages stay.
    _onSocket('chat_timer_changed', (data) {
      if (data is! Map ||
          data['context'] != _params.context.name ||
          data['contextId']?.toString() != _params.contextId) {
        return;
      }
      setDisappearTimer((data['seconds'] as num?)?.toInt());
    });

    // typing_started / typing_stopped
    _onSocket('typing_started', (data) {
      if (data is! Map || !_params.acceptsTyping(data)) return;
      final uid = data['userId']?.toString() ?? '';
      if (uid.isEmpty || uid == _myUserId) return;
      final updated = Set<String>.from(state.typingUserIds)..add(uid);
      state = state.copyWith(typingUserIds: updated);
    });
    _onSocket('typing_stopped', (data) {
      if (data is! Map || !_params.acceptsTyping(data)) return;
      final uid = data['userId']?.toString() ?? '';
      final updated = Set<String>.from(state.typingUserIds)..remove(uid);
      state = state.copyWith(typingUserIds: updated);
    });
    // backward-compat typing aliases
    switch (_params.context) {
      case ChatContext.friend:
        _onSocket('user_typing_personal', (d) => _handleLegacyTyping(d));
        _onSocket('friend_typing', (d) => _handleLegacyTyping(d));
      case ChatContext.trade:
        _onSocket('user_typing_trade', (d) => _handleLegacyTyping(d));
      case ChatContext.group:
        _onSocket(
          'group_typing_started',
          (d) => _handleLegacyTyping(d, isTyping: true),
        );
        _onSocket(
          'group_typing_stopped',
          (d) => _handleLegacyTyping(d, isTyping: false),
        );
      case ChatContext.ticket:
        break;
    }
  }

  void _handleLegacyTyping(dynamic d, {bool? isTyping}) {
    if (d is! Map || !_params.acceptsTyping(d)) return;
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
        return ['friend_message', 'new_friend_message'];
      case ChatContext.trade:
        return ['new_trade_message', 'new_message'];
      case ChatContext.group:
        return ['new_group_message'];
      case ChatContext.ticket:
        return ['ticket_message'];
    }
  }

  // ── EMIT TYPING ─────────────────────────────────────────────────────────
  /// Changes the timer for everybody in the chat, null for off. Returns null
  /// when the server has it, else why not. Only friend and group chats have
  /// one of their own.
  Future<String?> changeDisappearTimer(int? seconds) async {
    final base = switch (_params.context) {
      ChatContext.friend => '/friends/${_params.contextId}',
      ChatContext.group => '/group-chats/${_params.contextId}',
      _ => null,
    };
    if (base == null || AppConfig.demoMode) {
      setDisappearTimer(seconds);
      return null;
    }
    try {
      await apiClient.put('$base/disappearing', {'seconds': seconds ?? 0});
      if (mounted) setDisappearTimer(seconds);
      return null;
    } on ApiException catch (e) {
      return e.statusCode < 500 && e.code != null
          ? e.message
          : 'Not changed. Try again.';
    } catch (_) {
      return 'Not changed. Check your connection and try again.';
    }
  }

  bool _timerKnown = false;

  /// What the server says the chat's timer is. An older server says nothing,
  /// and what this phone holds stays.
  void _readTimer(Map<String, dynamic> body) {
    final seconds = body['disappearAfterSeconds'];
    _timerKnown =
        body['success'] != false &&
        (body['messages'] ?? body['data']) is List &&
        body.containsKey('disappearAfterSeconds') &&
        (seconds == null || (seconds is int && seconds > 0));
    if (body.containsKey('disappearAfterSeconds')) {
      setDisappearTimer((body['disappearAfterSeconds'] as num?)?.toInt());
    }
  }

  /// The timer new messages carry, as the chat has it.
  void setDisappearTimer(int? seconds) {
    if (state.disappearAfterSeconds == seconds) return;
    if (seconds != null) {
      _forgetDraft();
      _forgetHistory();
    }
    state = state.copyWith(
      disappearAfterSeconds: seconds,
      clearDisappear: seconds == null,
    );
  }

  void sendTyping(bool isTyping) {
    if (!_canSendOrdinary) return;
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

  // ── REACT, EDIT, DELETE ──────────────────────────────────────────────────
  // Nothing changes on screen before the server says it did, and an act that
  // did not happen is said in [notices].

  void reactToMessage(String messageId, String emoji) => _act(
    'react_to_message',
    messageId,
    {'emoji': emoji},
    demo: (m) => _toggled(m, emoji),
  );

  /// Keep an inline correction available until the server accepts it.
  Future<bool> editMessage(String messageId, String newContent) {
    if (!mounted ||
        !_canSendOrdinary ||
        state.messages.any((m) => m.id == messageId && m.isEncrypted)) {
      return Future.value(false);
    }
    final result = Completer<bool>();
    _act(
      'edit_message',
      messageId,
      {'newContent': newContent},
      demo: (m) => m.copyWith(text: newContent, isEdited: true),
      editResult: result,
    );
    return result.future;
  }

  /// Deletes for everyone in the chat.
  void deleteMessage(String messageId) {
    if (state.messages.any(
      (m) =>
          (m.id == messageId || m.localId == messageId) &&
          m.isTransactionRecord,
    )) {
      return;
    }
    _act(
      'delete_message',
      messageId,
      const {},
      demo: (m) => m.copyWith(isDeleted: true),
    );
  }

  final _starring = <String>{};

  /// This member's own star, on or off. Nobody else is told.
  Future<void> toggleStar(ChatMessage message) async {
    if (message.id.isEmpty || !_starring.add(message.id)) return;
    try {
      final now = await MessageActionService.toggleStar(
        context: _params.context == ChatContext.group ? 'group' : 'direct',
        messageId: message.id,
      );
      if (!mounted) return;
      _updateMessageById(
        message.id,
        (m) => m.copyWith(isStarred: now['isStarred'] == true),
      );
    } catch (e) {
      if (mounted) _notices.add('The star did not change. ${plainError(e)}');
    } finally {
      _starring.remove(message.id);
    }
  }

  static const _actTimeout = Duration(seconds: 12);

  /// Acts sent and not yet answered, by event and message (and emoji).
  final _acts =
      <
        (String, String),
        ({
          Timer timer,
          Completer<bool>? editResult,
          String? editText,
          bool addingReaction,
          DateTime? soundMarker,
        })
      >{};

  void _playMyReaction() {
    if (!_sameSession) return;
    if (_cueAllowed(preview: false, reaction: true)) {
      ChatSounds.reaction();
    } else {
      ChatSounds.note(ChatCue.reaction, CueOutcome.quietChat);
    }
  }

  void _act(
    String event,
    String messageId,
    Map<String, dynamic> extra, {
    required ChatMessage Function(ChatMessage) demo,
    Completer<bool>? editResult,
  }) {
    final emoji = extra['emoji'];
    final addingReaction =
        event == 'react_to_message' &&
        emoji is String &&
        state.messages.any(
          (m) =>
              m.id == messageId &&
              !m.isDeleted &&
              !m.isExpired &&
              !(m.reactions[emoji]?.contains(int.tryParse(_myUserId)) ?? false),
        );
    final key = (event, emoji == null ? messageId : '$messageId $emoji');
    if (messageId.isEmpty || _acts.containsKey(key)) {
      editResult?.complete(false);
      return;
    }
    final socket = SocketService.instance.rawSocket;
    if (socket == null && AppConfig.demoMode) {
      if (editResult == null) {
        _demoEcho(messageId, demo, reaction: addingReaction);
        return;
      }
      final timer = Timer(const Duration(milliseconds: 350), () {
        if (!mounted || !_settleAct(key)) return;
        _updateMessageById(messageId, demo);
      });
      _acts[key] = (
        timer: timer,
        editResult: editResult,
        editText: null,
        addingReaction: false,
        soundMarker: null,
      );
      return;
    }
    // Sent now, it would wait in the socket and happen at some later moment.
    if (socket == null || !socket.connected) {
      _notices.add(_actRefused(event, 'offline'));
      editResult?.complete(false);
      return;
    }
    final soundMarker = addingReaction && _sameSession
        ? ChatSounds.waiting(ChatCue.reaction)
        : null;
    final attempt = Timer(_actTimeout, () {
      if (!_settleAct(key, reason: 'no_answer')) return;
      // It may have happened all the same: the chat is read again.
      unawaited(catchUp());
    });
    _acts[key] = (
      timer: attempt,
      editResult: editResult,
      editText: extra['newContent'] as String?,
      addingReaction: addingReaction,
      soundMarker: soundMarker,
    );
    socket.emitWithAck(
      event,
      {
        'messageId': messageId,
        ...extra,
        'userId': _myUserId,
        'context': _params.context.name,
        'contextId': _params.contextId,
      },
      ack: ([dynamic reply]) {
        if (!mounted || !identical(_acts[key]?.timer, attempt)) return;
        final done = reply is Map && reply['ok'] == true;
        final settled = _settleAct(
          key,
          reason: done
              ? null
              : (reply is Map ? reply['reason']?.toString() : null) ?? 'failed',
        );
        // The room's event says the same; this does not wait for it. A
        // reaction adds up, so only the event with the full count draws it.
        if (settled && done && addingReaction) _playMyReaction();
        if (settled && done && event != 'react_to_message') {
          _confirmedContent(
            messageId,
            text: event == 'edit_message'
                ? extra['newContent'] as String
                : null,
            metadata: reply['metadata'],
          );
        }
      },
    );
  }

  /// Ends the wait for [key], saying why when it was refused. False when
  /// nothing was waiting.
  bool _settleAct((String, String) key, {String? reason}) {
    final attempt = _acts.remove(key);
    if (attempt == null) return false;
    attempt.timer.cancel();
    if (reason != null && _sameSession) {
      ChatSounds.unconfirmed(ChatCue.reaction, attempt.soundMarker);
    }
    if (key.$1 == 'edit_message' && reason == 'E2EE_REQUIRED') {
      _observeMode(true);
    }
    attempt.editResult?.complete(reason == null);
    if (reason != null) _notices.add(_actRefused(key.$1, reason));
    return true;
  }

  static String _actRefused(String event, String? reason) {
    final not = switch (event) {
      'edit_message' => 'Not changed.',
      'delete_message' => 'Not deleted.',
      _ => 'Reaction not added.',
    };
    return switch (reason) {
      'E2EE_REQUIRED' => 'Private chat. This message cannot be edited.',
      'too_old' => 'You can only edit a message for 15 minutes.',
      'not_member' => kNoLongerInGroup,
      kCannotContactCode => kCannotContactMessage,
      'offline' => '$not You are offline.',
      'no_answer' => 'No answer yet. Check the message before trying again.',
      'gone' => '$not This message is no longer here.',
      'not_allowed' || 'not_allowed_in_trade' => '$not This one is kept.',
      _ => '$not Try again.',
    };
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

  // An acknowledgement can be the only confirmation if the room disconnects
  // before its echo. Retire the stale phone copy in either case and overlay
  // the change on any response requested before the confirmation arrived.
  void _confirmedContent(String id, {String? text, Object? metadata}) {
    if (id.isEmpty) return;
    if (_groupHistory && _sameSession) {
      _changes++;
      _recent.forgetMessage(id);
      unawaited(
        _ref
            .read(directHistoryProvider)
            .forgetGroupMessage(_myUserId, _params.contextId, id),
      );
    }
    if (_direct) {
      _changes++;
      _recent.forgetMessage(id);
      unawaited(_ref.read(directHistoryProvider).forgetMessage(_myUserId, id));
    }
    ChatMessage apply(ChatMessage row) {
      if (row.isTransactionRecord || row.isDeleted) return row;
      if (text == null) return row.copyWith(isDeleted: true);
      if (row.isEncrypted) return row;
      return _withBindings(
        row.copyWith(text: text, isEdited: true),
        metadata,
        edited: true,
      );
    }

    for (final changes in _contentReads) {
      if (text == null || !changes.containsKey(id)) {
        changes[id] = apply;
      } else {
        final previous = changes[id]!;
        changes[id] = (row) => apply(previous(row));
      }
    }
    _updateMessageById(id, (row) {
      final updated = apply(row);
      if (updated.isDeleted) _indexPictures([updated]);
      return updated;
    });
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
  void _demoEcho(
    String messageId,
    ChatMessage Function(ChatMessage) apply, {
    bool reaction = false,
  }) {
    final t = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      _updateMessageById(messageId, apply);
      if (reaction && _canCue) ChatSounds.reaction();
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

  /// Keeps the message for the member to decide: "Try again" or "Delete".
  void _markFailed(String localId, {String? reason}) {
    if (!_isUnsent(localId)) return;
    ChatSounds.unconfirmed(ChatCue.sent, _audibleSends.remove(localId)?.at);
    _setStatus(localId, MessageStatus.failed);
    final unsent = _unsent[localId];
    if (unsent == null) return;
    unsent
      ..failed = true
      ..reason = reason;
    unawaited(_keep(unsent));
  }

  /// Keeps the message to be sent by itself.
  void _markWaiting(String localId) {
    if (_isUnsent(localId)) _setStatus(localId, MessageStatus.waiting);
  }

  void _setStatus(String localId, MessageStatus status) =>
      _updateMessage(localId, (m) => m.copyWith(status: status));
}
