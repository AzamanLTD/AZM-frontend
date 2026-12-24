// =============================================================================
// AZAMAN V3 — FRIEND CHAT SCREEN
//
// Real-time messaging with a friend. Supports text messages and special
// transfer message types (sent, request, completed, declined).
// Socket integration for live messaging and typing indicators.
// =============================================================================

import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/services/socket_service.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/chat_trust_metrics_provider.dart';
import 'package:azaman/screens/chat/forward_dialog.dart';
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/screens/tickets/ticket_dashboard_screen.dart';
import 'package:azaman/screens/tickets/ticket_workspace_screen.dart';
import 'package:azaman/screens/tickets/ticket_create_sheet.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/screens/friends/transfer_modal.dart';
import 'package:azaman/screens/send_money_screen.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/widgets/trust_breakdown_sheet.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/safety/blocked_chat_bar.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';
import 'package:azaman/widgets/chat_money_card.dart';
import 'package:azaman/widgets/disappearing_message_timer_sheet.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/typing_indicator_bubble.dart';
import 'package:azaman/widgets/top_edge_fade.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat_date_header.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/chat/chat_conversation_header.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat/chat_recap.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat/chat_unsent_actions.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart';

/// A money or ticket flow to open as soon as the conversation shows, so an
/// entry point outside the chat (the Recent bubbles, the chat list's action
/// pills) lands IN the conversation: whatever is sent or requested appears
/// right there as its money card.
enum ChatStartAction { send, request, ticket }

/// How tall the soft fade above the composer is, in dp.
const double _kComposerFade = 20;

class FriendChatScreen extends ConsumerStatefulWidget {
  final String friendshipId;
  final String friendUsername;
  final int friendId;

  /// Opened once, after the first frame. Null opens the plain chat.
  final ChatStartAction? startAction;

  const FriendChatScreen({
    super.key,
    required this.friendshipId,
    required this.friendUsername,
    required this.friendId,
    this.startAction,
  });

  @override
  ConsumerState<FriendChatScreen> createState() => _FriendChatScreenState();
}

class _FriendChatScreenState extends ConsumerState<FriendChatScreen>
    with WidgetsBindingObserver {
  ChatMessage? _replyTo;
  final FocusNode _composerFocus = FocusNode();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String? _highlightedMessageId;
  Timer? _highlightTimer;
  final FriendService _service = FriendService();

  List<Map<String, dynamic>> _messages = [];
  bool _isLoading = true;
  bool _isSending = false;
  bool _friendTyping = false;
  String? _friendProfilePic;
  bool _isFriendOnline = false;
  // Phase UI-POLISH (2026-05-26): tracks whether the text field is empty
  // so we can swap between the audio recorder mic and the text-send arrow.
  bool _hasInputText = false;
  // Phase UI-POLISH: while a voice note is uploading we lock the input so
  // a second hold can't kick off a parallel upload.
  final bool _isUploadingAudio = false;
  int _currentPage = 1;
  bool _hasMore = true;

  // Phase UI-4 (2026-05-26): Tickets Engine — counterparty presence banner.
  // When the friend opens any ticket workspace under this friendship, the
  // server emits `ticket_presence_update` with `viewing: true`. We render
  // a soft banner above the input bar; cleared on `viewing: false` or
  // after a 60-second idle timeout.
  String? _ticketPresenceTicketId;
  Timer? _presenceTimeout;

  Timer? _typingTimer;

  /// From the friends list until the chat itself answers.
  TeamBadge? _friendBadge;

  // PR #165 review finding 3 — SCOPED socket listener lifecycle. The
  // chat screen stores the EXACT callbacks it registered so dispose can
  // remove ONLY them (`socket.off(event, handler)`). A bare
  // `socket.off(event)` would also strip FriendProvider's own
  // `friend_message` listener (shared unread/message state) and any other
  // component's listener — one closed chat screen must never deafen the
  // rest of the app.
  void Function(dynamic)? _onFriendMessage;
  void Function(dynamic)? _onFriendTyping;
  void Function(dynamic)? _onTicketPresence;
  void Function(dynamic)? _onTicketStatus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _friendBadge = ref.read(friendProvider).teamBadgeOf(widget.friendId);
    _loadMessages();
    _setupSocketListeners();

    // Phase UI-6 (2026-05-27): prime the persistent trust-metric line
    // under the friend's name in the AppBar. Cheap call (two parallel
    // COUNTs server-side); we trigger it post-frame so it doesn't
    // contend with the initial message-list paint.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(chatTrustMetricsProvider(widget.friendshipId).notifier)
          .primeIfNeeded();
      // The chat list has not said whether they are blocked (it has not been
      // read yet): the blocked list does.
      if (ref.read(friendProvider).blockedByMe(widget.friendId) == null) {
        ref.read(blockedPeopleProvider.notifier).ensureLoaded();
      }
    });

    final start = widget.startAction;
    if (start != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        switch (start) {
          case ChatStartAction.send:
            _openSendComposer();
          case ChatStartAction.request:
            _openRequestModal();
          case ChatStartAction.ticket:
            if (LaunchEdition.externalRecords || _sendWaits()) return;
            _openTicketSheet();
        }
      });
    }

    // Listen for scroll to load more
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 200) {
        ref
            .read(
              premiumChatProvider(
                ChatContextParams(
                  context: ChatContext.friend,
                  contextId: widget.friendshipId,
                ),
              ).notifier,
            )
            .loadMessages(loadMore: true);
      }
    });
  }

  Route<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    OpenConversations.entered(
      OpenConversations.friend(widget.friendshipId),
      _route,
    );
  }

  @override
  void dispose() {
    OpenConversations.left(
      OpenConversations.friend(widget.friendshipId),
      _route,
    );
    _messageController.dispose();
    _composerFocus.dispose();
    _highlightTimer?.cancel();
    _scrollController.dispose();
    _typingTimer?.cancel();
    _presenceTimeout?.cancel();
    final socket = SocketService.instance.rawSocket;
    // Scoped removal: only the callbacks THIS screen registered come off.
    // FriendProvider's friend_message listener (shared unread/message
    // state) and any other component's listener stay attached.
    if (socket != null) {
      if (_onFriendTyping != null) socket.off('friend_typing', _onFriendTyping);
      if (_onFriendMessage != null)
        socket.off('friend_message', _onFriendMessage);
      if (_onTicketPresence != null)
        socket.off('ticket_presence_update', _onTicketPresence);
      if (_onTicketStatus != null)
        socket.off('ticket_status_changed', _onTicketStatus);
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Messages can be missed while the phone keeps the app in the background,
  /// with or without a dropped connection.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(
      ref
          .read(
            premiumChatProvider(
              ChatContextParams(
                context: ChatContext.friend,
                contextId: widget.friendshipId,
              ),
            ).notifier,
          )
          .catchUp(),
    );
  }

  // ===========================================================================
  // SOCKET SETUP
  // ===========================================================================

  void _setupSocketListeners() {
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;

    // ── Realtime message convergence (unified Send, 2026-10-20) ────────
    // The backend emits `friend_message` to the receiver's user room the
    // moment a transfer (or text) commits. Deduped by canonical message
    // id: an already-rendered message (API reload vs socket echo race,
    // retry replay, reconnect replay) is never inserted twice, so one
    // committed transfer renders exactly once.
    _onFriendMessage = (data) {
      if (!mounted || data is! Map<String, dynamic>) return;
      if (data['friendshipId']?.toString() != widget.friendshipId) return;
      final id = data['id']?.toString();
      if (id == null || id.isEmpty) return;
      if (_messages.any((m) => m['id']?.toString() == id)) return;
      setState(() {
        _messages.insert(0, Map<String, dynamic>.from(data));
        // Newest-first list (the API returns createdAt desc); the socket
        // payload carries the same DirectMessage shape.
        _messages.sort(
          (a, b) => (b['createdAt']?.toString() ?? '').compareTo(
            a['createdAt']?.toString() ?? '',
          ),
        );
      });
    };
    socket.on('friend_message', _onFriendMessage!);

    // Listen for typing indicator
    _onFriendTyping = (data) {
      if (data is Map<String, dynamic> &&
          data['friendshipId']?.toString() == widget.friendshipId) {
        setState(() => _friendTyping = true);
        _typingTimer?.cancel();
        _typingTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _friendTyping = false);
        });
      }
    };
    socket.on('friend_typing', _onFriendTyping!);

    // Phase UI-4: Tickets Engine presence updates. Fired when the
    // counterparty opens or closes any ticket workspace under this
    // friendship. We only react if the event is scoped to OUR friendship
    // and the user reported is NOT us (we shouldn't see our own banner).
    final myUserId = ref.read(authProvider).user?.id;
    _onTicketPresence = (data) {
      if (!mounted) return;
      if (data is! Map<String, dynamic>) return;
      if (data['friendshipId']?.toString() != widget.friendshipId) return;
      final eventUserId = data['userId'];
      final viewing = data['viewing'] == true;
      if (myUserId != null && eventUserId == myUserId) return; // self-event
      setState(() {
        _ticketPresenceTicketId = viewing
            ? (data['ticketId']?.toString() ?? 'unknown')
            : null;
      });
      _presenceTimeout?.cancel();
      if (viewing) {
        // Auto-clear after 60s in case we miss the matching `viewing: false`
        // (background flips, dropped connection, etc.)
        _presenceTimeout = Timer(const Duration(seconds: 60), () {
          if (mounted) setState(() => _ticketPresenceTicketId = null);
        });
      }
    };
    socket.on('ticket_presence_update', _onTicketPresence!);

    // Phase UI-6: refresh trust metrics whenever a ticket lifecycle
    // transition lands. CLOSED is the only one that bumps the count, but
    // a CANCELLED → REOPENED → CLOSED cycle is legal and we don't want
    // to maintain that bookkeeping client-side. One refresh per status
    // change is cheap and always correct.
    _onTicketStatus = (data) {
      if (!mounted) return;
      if (data is! Map<String, dynamic>) return;
      if (data['friendshipId']?.toString() != widget.friendshipId) return;
      ref
          .read(chatTrustMetricsProvider(widget.friendshipId).notifier)
          .refresh();
    };
    socket.on('ticket_status_changed', _onTicketStatus!);
  }

  // ===========================================================================
  // DATA LOADING
  // ===========================================================================

  Future<void> _loadMessages({bool loadMore = false}) async {
    final token = ref.read(authProvider).user?.token;
    if (token == null) return;

    if (loadMore) {
      _currentPage++;
    } else {
      _currentPage = 1;
    }

    try {
      final result = await _service.getMessages(
        widget.friendshipId,
        token,
        page: _currentPage,
      );

      final msgs = List<Map<String, dynamic>>.from(result['messages'] ?? []);
      final friendData = result['friend'] as Map<String, dynamic>?;
      if (friendData != null && mounted) {
        setState(() {
          _friendProfilePic = friendData['profilePictureUrl']?.toString();
          _friendBadge = TeamBadge.parse(friendData['teamBadge']);
          _isFriendOnline = friendData['isOnline'] == true;
        });
      }

      // The request is async — the user may have already left the chat
      // when it answers (found by the socket-scoping regression suite:
      // setState-after-dispose on a slow/failing response). Never touch
      // state for a dead screen.
      if (!mounted) return;
      setState(() {
        if (loadMore) {
          _messages.addAll(msgs);
        } else {
          _messages = msgs;
        }
        _hasMore = result['hasMore'] ?? false;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
      debugPrint('FriendChat._loadMessages error: $e');
    }
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 100 &&
        _hasMore &&
        !_isLoading) {
      _loadMessages(loadMore: true);
    }
  }

  /// Scroll to a specific message by localId and highlight it briefly.
  /// Used by search results tap → jump to message in the conversation.
  void _jumpToMessage(String messageLocalId) {
    final chatState = ref.read(
      premiumChatProvider(
        ChatContextParams(
          context: ChatContext.friend,
          contextId: widget.friendshipId,
        ),
      ),
    );
    final messages = chatState.messages;
    final index = messages.indexWhere(
      (m) => m.localId == messageLocalId || m.id == messageLocalId,
    );
    if (index == -1) return;

    // Since ListView is reversed, index 0 = bottom. To scroll to a message
    // we need to calculate the offset. Each item is approximately 60-80px,
    // but exact measurement requires the actual item positions.
    // Use jumpTo with approximate offset as fallback, or use scroll-to-index pattern.
    // For now, use the key-based approach via scrollController.

    setState(() {
      _highlightedMessageId = messageLocalId;
    });

    // Auto-clear highlight after 2 seconds
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _highlightedMessageId = null;
        });
      }
    });
  }

  void _openSearch() {
    // NEW-A: canonical message-search route; the 'direct' scoping context
    // travels as extra so the location itself stays parameter-clean.
    context
        .push(
          AzRoutes.messageSearch(widget.friendshipId),
          extra: const {'conversationContext': 'direct'},
        )
        .then((result) {
          if (result != null && result is Map<String, dynamic>) {
            final messageId = result['id'] as String?;
            final localId = result['localId'] as String?;
            _jumpToMessage(messageId ?? localId ?? '');
          }
        });
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    // jumpTo (not animateTo) so the local-send bubble lands within the
    // 100 ms SLA (Req 1.5). For inbound socket messages the same call
    // is fine — we're already at offset 0 in 99% of cases.
    _scrollController.jumpTo(0);
  }

  /// The newest message from the friend that was reported as read.
  String? _readUpTo;

  /// The newest message is on screen. Tell the server once for each new
  /// message from the friend: only what was really seen counts as read.
  void _onNewestSeen(String _) {
    final incoming = ref
        .read(
          premiumChatProvider(
            ChatContextParams(
              context: ChatContext.friend,
              contextId: widget.friendshipId,
            ),
          ),
        )
        .messages
        .where((m) => !m.isMe && m.id.isNotEmpty)
        .firstOrNull;
    if (incoming == null || incoming.id == _readUpTo) return;
    _readUpTo = incoming.id;
    unawaited(_markAsRead());
  }

  Future<void> _markAsRead() async {
    final mark = _readUpTo;
    // FIX (2026-07-06): this is fired-and-forgotten from initState (not
    // awaited by any caller), so any exception here -- most commonly a
    // 401 because the session's access token expired mid-use -- surfaced
    // as an unhandled exception with nowhere to catch it. It's a
    // best-effort background call: a failure here should never crash or
    // disrupt the chat screen the user is actively looking at.
    try {
      final token = ref.read(authProvider).user?.token;
      if (token == null) return _markLost(mark);
      await _service.markAsRead(widget.friendshipId, token);
      // Refresh unread count in provider
      if (mounted) ref.read(friendProvider).fetchUnreadCount();
    } on ApiException catch (e) {
      _markLost(mark);
      if (e.statusCode == 401) {
        // Session expired -- the app's normal auth-refresh/redirect-to-login
        // flow (triggered elsewhere on the next real user action) will
        // handle re-authentication. Nothing to do here but avoid crashing.
        debugPrint('[FriendChat] markAsRead skipped: session expired.');
      } else {
        debugPrint(
          '[FriendChat] markAsRead failed: ${e.message} (${e.statusCode})',
        );
      }
    } catch (e) {
      _markLost(mark);
      debugPrint('[FriendChat] markAsRead failed: $e');
    }
  }

  /// The mark did not reach the server. The next look at the newest message
  /// (the chat catches up when the connection returns) sends it again.
  void _markLost(String? mark) {
    if (_readUpTo == mark) _readUpTo = null;
  }

  // ===========================================================================
  // SENDING MESSAGES
  // ===========================================================================

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _isSending) return;

    final token = ref.read(authProvider).user?.token;
    if (token == null) return;

    _messageController.clear();

    // Phase 4.1 (Susu Sprint, 2026-05-31) — Req 1.5: the sent bubble
    // must appear at the bottom of the visible area within 100 ms of
    // the send action. We insert an optimistic placeholder immediately
    // (synchronous setState), pin the viewport to the bottom, and let
    // the network call complete in the background. When the server's
    // `friend_message` echo arrives, the echo's `clientNonce` matches
    // the placeholder and the inbound handler swaps the row in place
    // rather than duplicating it.
    final myUserId = ref.read(authProvider).user?.id;
    final clientNonce =
        '${DateTime.now().microsecondsSinceEpoch}-${text.hashCode}';
    final optimistic = <String, dynamic>{
      'clientNonce': clientNonce,
      'content': text,
      'senderId': myUserId,
      'createdAt': DateTime.now().toIso8601String(),
      'type': 'TEXT',
      'friendshipId': widget.friendshipId,
      '_pending': true,
    };

    setState(() {
      _messages.insert(0, optimistic);
      _hasInputText = false;
      _isSending = true;
    });
    _scrollToBottom();

    try {
      final result = await _service.sendMessage(
        widget.friendshipId,
        text,
        token,
      );

      // Swap optimistic row for the server-canonical record, preserving
      // chat order. If the echo already arrived via socket and replaced
      // the placeholder, the indexWhere returns -1 and we no-op.
      final serverMsg = result['message'];
      if (serverMsg is Map<String, dynamic>) {
        final idx = _messages.indexWhere(
          (m) => m['clientNonce']?.toString() == clientNonce,
        );
        if (idx != -1 && mounted) {
          // Carry the nonce through so a subsequent socket echo can
          // de-dupe against this row (the BE doesn't always echo back
          // to the sender, but if it does, this prevents a duplicate).
          setState(
            () => _messages[idx] = {...serverMsg, 'clientNonce': clientNonce},
          );
        }
      }
    } catch (e) {
      debugPrint('FriendChat._sendMessage error: $e');
      // Mark the optimistic row as failed instead of removing it — the
      // user keeps the visual breadcrumb, the bubble's _pending flag
      // tracks the failure, and a retry path can re-attempt later.
      if (mounted) {
        setState(() {
          final idx = _messages.indexWhere(
            (m) => m['clientNonce']?.toString() == clientNonce,
          );
          if (idx != -1) {
            _messages[idx] = {
              ..._messages[idx],
              '_failed': true,
              '_pending': false,
            };
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Message not sent. ${plainError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _emitTyping() {
    SocketService.instance.rawSocket?.emit('typing_friend', {
      'friendshipId': widget.friendshipId,
    });
  }

  // ===========================================================================
  // TRANSFER ACTIONS
  // ===========================================================================

  void _openRecord(String kind) {
    pushWithVerticalTransition(
      context,
      MoneyRouteGuard(
        child: ExternalPaymentsScreen(
          friendshipId: widget.friendshipId,
          friendName: widget.friendUsername,
          initialKind: kind,
        ),
      ),
    );
  }

  Future<void> _openSendComposer() async {
    if (LaunchEdition.externalRecords) {
      _openRecord('SEND');
      return;
    }
    // Launch edition: sending in a chat waits; show the breakable glass instead.
    if (_sendWaits()) return;
    // The SAME money gate as the /send route: a chat entry must never land
    // on a live composer while money is locked (it pushed past
    // MoneyRouteGuard before, since it does not go through the router).
    final sent = await pushWithVerticalTransition(
      context,
      MoneyRouteGuard(
        child: SendMoneyScreen.toFriend(
          recipient: SendRecipient.friend(
            username: widget.friendUsername,
            friendshipId: widget.friendshipId,
          ),
        ),
      ),
    );
    if (sent == true && mounted) {
      // One canonical refresh — the backend owns the chat record; no
      // client-side completion event is fabricated.
      _loadMessages();
      ref.read(friendProvider).fetchFriends();
    }
  }

  /// True while the launch edition holds sending and requesting back. The
  /// buttons for them are not built; this only guards a start action that
  /// arrives from elsewhere (a link, a stale route).
  bool _sendWaits() => ref.read(featureLockedProvider(LaunchFeature.send));

  void _openTicketSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TicketCreateSheet(
        friendshipId: widget.friendshipId,
        peerName: widget.friendUsername,
      ),
    );
  }

  /// Request-funds rail: unchanged endpoint, signed-intent confirmation,
  /// biometric/2FA safeguards, fulfill/decline flows. The modal now opens
  /// directly on Request; Send lives in the shared composer.
  void _openRequestModal() {
    if (LaunchEdition.externalRecords) return _openRecord('REQUEST');
    if (_sendWaits()) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TransferModal(
        friendshipId: widget.friendshipId,
        friendUsername: widget.friendUsername,
        initialSendMode: false,
      ),
    ).then((result) {
      if (result == true) {
        // Refresh messages to show the request
        _loadMessages();
        ref.read(friendProvider).fetchFriends();
      }
    });
  }

  // ===========================================================================
  // TICKETS (Phase UI-4)
  // ===========================================================================

  void _openTicketDashboard() {
    pushWithVerticalTransition(
      context,
      TicketDashboardScreen(
        friendshipId: widget.friendshipId,
        friendUsername: widget.friendUsername,
      ),
    ).then((_) {
      // Refresh messages so any new TICKET_LINK event cards appear in
      // the parent chat feed.
      _loadMessages();
    });
  }

  void _openTicket(String ticketId) {
    pushWithVerticalTransition(
      context,
      TicketWorkspaceScreen(
        ticketId: ticketId,
        friendUsername: widget.friendUsername,
      ),
    );
  }

  // ===========================================================================
  // CHAT PROFILE + VAULT (Phase UI-5)
  // ===========================================================================

  void _openChatProfile() {
    pushWithVerticalTransition(
      context,
      ChatProfileScreen(
        friendshipId: widget.friendshipId,
        fallbackUsername: widget.friendUsername,
      ),
    );
  }

  // ===========================================================================
  // BLOCK AND REPORT
  // ===========================================================================

  SafetyPerson get _friendAsPerson => SafetyPerson(
    id: widget.friendId,
    name: widget.friendUsername,
    avatarUrl: _friendProfilePic,
  );

  void _openSafetyMenu() {
    _composerFocus.unfocus();
    showSafetyMenu(
      context,
      target: ReportTarget(ReportTargetType.user, '${widget.friendId}'),
      reportWhat: _friendAsPerson.shownName,
      person: _friendAsPerson,
      // The composer gives way to the blocked bar, which says it.
      announce: false,
    );
  }

  void _reportMessage(ChatMessage message) => showReportSheet(
    context,
    target: ReportTarget(ReportTargetType.directMessage, message.id),
    reportWhat: 'this message',
    person: _friendAsPerson,
  );

  // ===========================================================================
  // TRUST BREAKDOWN POPUP (Phase UI-7)
  // ===========================================================================

  void _showTrustBreakdown() {
    final state = ref.read(chatTrustMetricsProvider(widget.friendshipId));
    final metrics = state.metrics;
    if (metrics == null) {
      // Metrics haven't landed yet — fall through to the full profile
      // screen rather than show an empty sheet. Cheap fallback that
      // preserves the user's intent ("show me reputation detail").
      _openChatProfile();
      return;
    }
    showTrustBreakdownSheet(
      context,
      username: widget.friendUsername,
      breakdown: metrics.breakdown,
      rating: metrics.rating,
      positiveReviews: metrics.positiveReviews,
      negativeReviews: metrics.negativeReviews,
      isVerifiedVendor: metrics.isVerifiedVendor,
    );
  }

  Future<void> _fulfillTransfer(String transferId) async {
    final token = ref.read(authProvider).user?.token;
    if (token == null) return;

    try {
      await _service.fulfillTransfer(transferId, token);
      _loadMessages();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Transfer fulfilled successfully!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(moneyOutFailureText(e, action: 'transfer'))),
        );
      }
    }
  }

  Future<void> _declineTransfer(String transferId) async {
    final token = ref.read(authProvider).user?.token;
    if (token == null) return;

    try {
      await _service.declineTransfer(transferId, token);
      _loadMessages();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Not declined. ${plainError(e)}')),
        );
      }
    }
  }

  // ===========================================================================
  // REPLIES
  // ===========================================================================

  /// Quotes [m] above the composer and opens the keyboard.
  void _startReply(ChatMessage m) {
    if (m.id.isEmpty) {
      // The server does not have this message yet, so a reply to it would
      // reach the friend without its quote.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You can reply once this message has been sent.'),
        ),
      );
      return;
    }
    setState(() => _replyTo = m);
    _composerFocus.requestFocus();
    SemanticsService.sendAnnouncement(
      View.of(context),
      'Replying to ${_senderNameOf(m)}',
      Directionality.of(context),
    );
  }

  /// Opens the forward picker for [m]. Called after the menu has closed, so
  /// it uses the screen's context, not the bubble's.
  void _forward(ChatMessage m) {
    if (!mounted) return;
    ForwardDialog.show(
      context: context,
      messageId: m.id,
      fromContext: 'direct',
    );
  }

  String _senderNameOf(ChatMessage m) =>
      m.senderUsername ??
      (m.isMe
          ? ref.read(authProvider).user?.username ?? 'Message'
          : widget.friendUsername);

  /// The money event [m] shows as a card in this thread, or null: not money,
  /// or a card that waits for launch and so does not appear.
  ChatMoneyEvent? _shownMoney(
    ChatMessage m, {
    required bool sendWaits,
    required bool billsWait,
  }) {
    final waits = switch (m.kind) {
      MessageKind.billPayRequest => billsWait,
      MessageKind.financeMoment =>
        sendWaits &&
            ChatFinanceData.fromMessage(m)?.kind != ChatFinanceKind.receipt,
      _ => sendWaits,
    };
    return waits ? null : ChatMoneyEvent.of(m);
  }

  // ===========================================================================
  // BUILD
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    final params = ChatContextParams(
      context: ChatContext.friend,
      contextId: widget.friendshipId,
    );
    final chatState = ref.watch(premiumChatProvider(params));
    final myUserId =
        int.tryParse(ref.read(authProvider).user?.id.toString() ?? '0') ?? 0;

    final tone = ChatTone.of(ref.watch(themeProvider));
    final blocked = ref.watch(isBlockedProvider(widget.friendId));

    final moneyLocked = !ref.watch(moneyAccessProvider).canViewMoney;
    final sendWaits = ref.watch(featureLockedProvider(LaunchFeature.send));
    final billsWait = ref.watch(featureLockedProvider(LaunchFeature.bills));
    final outcomes = ChatMoneyEvent.outcomes(chatState.messages);
    final byId = {
      for (final m in chatState.messages)
        if (m.id.isNotEmpty) m.id: m,
    };
    ChatMoneyEvent? moneyOf(ChatMessage m) => _shownMoney(
      ChatMoneyEvent.withOutcome(m, outcomes),
      sendWaits: sendWaits,
      billsWait: billsWait,
    );

    // A quoted money event follows its original while that is loaded, so its
    // amount obeys the money lock and its status is the current one.
    ChatMessage asShown(ChatMessage m) {
      final quotedId = m.replyToId;
      if (quotedId == null) return ChatMoneyEvent.withOutcome(m, outcomes);
      final original = byId[quotedId];
      final quote =
          (original == null ? null : moneyOf(original))?.line(
            locked: moneyLocked,
          ) ??
          ChatMoneyEvent.labelForStoredQuote(m.replyToText);
      return quote == null ? m : m.copyWith(replyToText: quote);
    }

    final replyTo = _replyTo;
    final replyMoney = replyTo == null
        ? null
        : moneyOf(byId[replyTo.id] ?? replyTo);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: tone.groundFill,
        body: ChatToneScope(
          tone: tone,
          child: Column(
            children: [
              ChatConversationHeader(
                tone: tone,
                onBack: () => Navigator.pop(context),
                onTitleTap: _openChatProfile,
                avatar: ChatAvatar(
                  imageUrl: _friendProfilePic,
                  name: widget.friendUsername,
                  size: 40,
                  showOnlineDot: _isFriendOnline && !blocked,
                  isOnline: _isFriendOnline && !blocked,
                  heroTag: 'avatar-${widget.friendId}',
                ),
                title: _ChatHeaderTitle(
                  friendshipId: widget.friendshipId,
                  username: widget.friendUsername,
                  badge: _friendBadge,
                  isFriendTyping:
                      !blocked &&
                      (_friendTyping || chatState.typingUserIds.isNotEmpty),
                  onTrustTapped: _showTrustBreakdown,
                ),
                // The profile opens from the name and avatar.
                actions: [
                  ChatHeaderAction(
                    icon: Icons.search_rounded,
                    tooltip: 'Search messages',
                    onTap: _openSearch,
                  ),
                  ChatHeaderAction(
                    icon: Icons.timer_outlined,
                    tooltip: chatState.disappearAfterSeconds != null
                        ? 'Disappearing: ${chatState.disappearLabel}'
                        : 'Disappearing messages',
                    color: chatState.disappearAfterSeconds != null
                        ? c.accent
                        : null,
                    onTap: () => showDisappearTimerSheet(context, params),
                  ),
                  ChatHeaderAction(
                    icon: HugeIconsStroke.moreVertical,
                    tooltip: 'Report or block',
                    onTap: _openSafetyMenu,
                  ),
                ],
              ),
              // Banner for ticket presence
              if (_ticketPresenceTicketId != null)
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  decoration: BoxDecoration(
                    color: tone.incomingFill,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 14,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.visibility, color: c.accent, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${widget.friendUsername} is viewing a ticket workspace',
                          style: TextStyle(color: c.accent, fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: () => pushWithVerticalTransition(
                          context,
                          TicketWorkspaceScreen(
                            ticketId: _ticketPresenceTicketId!,
                            friendUsername: widget.friendUsername,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Join',
                          style: TextStyle(
                            color: c.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: chatState.isLoading && chatState.messages.isEmpty
                          ? Center(
                              child: CircularProgressIndicator(
                                color: tone.groundInk,
                                strokeWidth: 2,
                              ),
                            )
                          : chatState.messages.isEmpty
                          ? ChatEmptyHint(
                              ink: tone.groundInk,
                              name: widget.friendUsername,
                              failed: chatState.errorMessage != null,
                            )
                          : TopEdgeFade.bottom(
                              extent: _kComposerFade,
                              child: ChatMessageList(
                                controller: _scrollController,
                                messages: chatState.messages,
                                hasMore: chatState.hasMore,
                                tone: tone,
                                onNewestSeen: _onNewestSeen,
                                // The top gap clears the floating Recap pill, so the oldest card
                                // is never drawn under it.
                                // The bottom gap equals the composer fade, so the newest
                                // message rests fully clear of it.
                                padding: const EdgeInsets.fromLTRB(
                                  4,
                                  52,
                                  4,
                                  8 + _kComposerFade,
                                ),
                                itemBuilder: (ctx, i) {
                                  final msg = chatState.messages[i];
                                  final chat = ref.read(
                                    premiumChatProvider(params).notifier,
                                  );
                                  final msgDate = msg.timestamp;
                                  final prevMsg =
                                      i < chatState.messages.length - 1
                                      ? chatState.messages[i + 1]
                                      : null;
                                  final showDateHeader =
                                      prevMsg == null ||
                                      msgDate.day != prevMsg.timestamp.day ||
                                      msgDate.month !=
                                          prevMsg.timestamp.month ||
                                      msgDate.year != prevMsg.timestamp.year;

                                  // Nothing is sent to someone they blocked;
                                  // an unsent message can still be deleted.
                                  final retry = blocked
                                      ? null
                                      : () => chat.retryMessage(msg.localId);

                                  final bubble = PremiumMessageBubble(
                                    key: ValueKey(msg.localId),
                                    isHighlighted:
                                        _highlightedMessageId == msg.localId ||
                                        _highlightedMessageId == msg.id,
                                    message: asShown(msg),
                                    joinsOlder: ChatRun.joins(msg, prevMsg),
                                    joinsNewer: ChatRun.joins(
                                      msg,
                                      i > 0 ? chatState.messages[i - 1] : null,
                                    ),
                                    myUserId: myUserId,
                                    showAvatar: false,
                                    showSenderName: false,
                                    peerName: widget.friendUsername,
                                    peerAvatar: _friendProfilePic,
                                    onRequestAgain: _openRequestModal,
                                    onReply: (_) => _startReply(msg),
                                    onReact: (id, emoji) => ref
                                        .read(
                                          premiumChatProvider(params).notifier,
                                        )
                                        .reactToMessage(id, emoji),
                                    onEdit: (m) =>
                                        _showEditDialog(context, c, m, params),
                                    onDelete: (id) => id.isEmpty
                                        ? chat.discardMessage(msg.localId)
                                        : chat.deleteMessage(id),
                                    onRetry: retry,
                                  );
                                  final money = moneyOf(msg);

                                  return Column(
                                    children: [
                                      if (showDateHeader)
                                        ChatDateHeader(date: msgDate),
                                      if (money == null)
                                        ChatForwardScope(
                                          key: ValueKey(
                                            'forward-${msg.localId}',
                                          ),
                                          onForward: _forward,
                                          child: ChatSafetyScope(
                                            onReport: _reportMessage,
                                            child: bubble,
                                          ),
                                        )
                                      else
                                        ChatMoneyReply(
                                          key: ValueKey(
                                            'money-reply-${msg.localId}',
                                          ),
                                          isMe: msg.isMe,
                                          label: money.spoken(
                                            isMe: msg.isMe,
                                            friendName: widget.friendUsername,
                                          ),
                                          onReply: () => _startReply(msg),
                                          child: bubble,
                                        ),
                                      ChatUnsentActions(
                                        message: msg,
                                        tone: tone,
                                        reason: chat.failureReason(msg.localId),
                                        onRetry: retry,
                                        onDelete: () =>
                                            chat.discardMessage(msg.localId),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: ChatToneBlend(tone: tone),
                    ),
                    Positioned.fill(
                      child: ChatRecapPill(
                        recap: ChatRecap.from(
                          chatState.messages,
                          hasMore: chatState.hasMore,
                        ),
                        tone: tone,
                      ),
                    ),
                  ],
                ),
              ),

              if (chatState.typingUserIds.isNotEmpty && !blocked)
                TypingBubble(colors: c),

              if (blocked)
                BlockedChatBar(person: _friendAsPerson, tone: tone)
              else
                PremiumChatInput(
                  focusNode: _composerFocus,
                  replyTo: replyTo?.copyWith(
                    senderUsername: _senderNameOf(replyTo),
                    text:
                        replyMoney?.line(locked: moneyLocked) ??
                        ChatMoneyEvent.of(replyTo)?.label,
                  ),
                  onClearReply: () => setState(() => _replyTo = null),
                  // Launch edition: while sending waits, Send, Request and
                  // Tickets are not offered at all.
                  onSendMoney:
                      !LaunchEdition.externalRecords &&
                          ref.watch(featureLockedProvider(LaunchFeature.send))
                      ? null
                      : () => _openSendComposer(),
                  onRequestMoney:
                      !LaunchEdition.externalRecords &&
                          ref.watch(featureLockedProvider(LaunchFeature.send))
                      ? null
                      : _openRequestModal,
                  onTickets:
                      LaunchEdition.externalRecords ||
                          ref.watch(featureLockedProvider(LaunchFeature.send))
                      ? null
                      : _openTicketSheet,
                  onSendText: (text) {
                    ref
                        .read(premiumChatProvider(params).notifier)
                        .sendTextMessage(
                          text,
                          replyToId: replyTo?.id,
                          // Only the kind of a money event is stored: never its
                          // amount or its status.
                          replyToText: replyTo == null
                              ? null
                              : ChatMoneyEvent.of(replyTo)?.label ??
                                    replyTo.quoteText,
                          replyToSenderName: replyTo == null
                              ? null
                              : _senderNameOf(replyTo),
                        );
                    setState(() => _replyTo = null);
                  },
                  onSendSticker: !params.allowsStickers
                      ? null
                      : (assetPath) {
                          final sent = ref
                              .read(premiumChatProvider(params).notifier)
                              .sendSticker(
                                assetPath,
                                replyToId: replyTo?.id,
                                replyToText: replyTo == null
                                    ? null
                                    : ChatMoneyEvent.of(replyTo)?.label ??
                                          replyTo.quoteText,
                                replyToSenderName: replyTo == null
                                    ? null
                                    : _senderNameOf(replyTo),
                              );
                          if (sent && replyTo != null) {
                            setState(() => _replyTo = null);
                          }
                        },
                  onSendMedia:
                      ({
                        required mediaUrl,
                        required mediaType,
                        required messageType,
                        mimeType,
                        size,
                        duration,
                        waveformPeaks,
                        linkPreview,
                        caption,
                        width,
                        height,
                      }) {
                        ref
                            .read(premiumChatProvider(params).notifier)
                            .sendMediaMessage(
                              mediaUrl: mediaUrl,
                              mediaType: mediaType,
                              messageType: messageType,
                              mimeType: mimeType,
                              size: size,
                              duration: duration,
                              waveformPeaks: waveformPeaks,
                              linkPreview: linkPreview,
                              caption: caption,
                              width: width,
                              height: height,
                              replyToId: replyTo?.id,
                              replyToText: replyTo == null
                                  ? null
                                  : ChatMoneyEvent.of(replyTo)?.label ??
                                        replyTo.quoteText,
                              replyToSenderName: replyTo == null
                                  ? null
                                  : _senderNameOf(replyTo),
                            );
                        if (replyTo != null && mounted)
                          setState(() => _replyTo = null);
                      },
                  onTypingChanged: (isTyping) => ref
                      .read(premiumChatProvider(params).notifier)
                      .sendTyping(isTyping),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEditDialog(
    BuildContext ctx,
    AzamanColors c,
    ChatMessage msg,
    ChatContextParams params,
  ) {
    final editCtrl = TextEditingController(text: msg.text);
    showDialog(
      context: ctx,
      builder: (_) => AlertDialog(
        backgroundColor: c.card,
        title: Text(
          'Edit Message',
          style: TextStyle(color: c.textPrimary, fontSize: 16),
        ),
        content: TextField(
          controller: editCtrl,
          maxLines: null,
          style: TextStyle(color: c.textPrimary),
          decoration: InputDecoration(
            hintText: 'Edit your message',
            hintStyle: TextStyle(color: c.textTertiary),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: c.textTertiary)),
          ),
          TextButton(
            onPressed: () {
              final newText = editCtrl.text.trim();
              if (newText.isNotEmpty) {
                ref
                    .read(premiumChatProvider(params).notifier)
                    .editMessage(msg.id, newText);
              }
              Navigator.pop(ctx);
            },
            child: Text('Save', style: TextStyle(color: c.accent)),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // HELPERS
  // ===========================================================================

  String _formatTime(dynamic timestamp) {
    if (timestamp == null) return '';
    try {
      final dt = DateTime.parse(timestamp.toString()).toLocal();
      final now = DateTime.now();
      final diff = now.difference(dt);

      if (diff.inMinutes < 1) return 'now';
      if (diff.inHours < 1) return '${diff.inMinutes}m';
      if (diff.inDays < 1) {
        return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }
      if (diff.inDays < 7) return '${diff.inDays}d';
      return '${dt.day}/${dt.month}';
    } catch (_) {
      return '';
    }
  }
}

// =============================================================================
// CHAT HEADER TITLE — Phase UI-6 (2026-05-27)
//
// AppBar title block: avatar (in caller) + username + persistent trust-metric
// subtitle. Renders as:
//
//   <username>                                    (verified ✓ — vendors only)
//   ⭐ 4.9 · 120 Completed Transactions
//
// Behaviour:
//   • The trust line is the DEFAULT subtitle. It persists for as long as the
//     screen is mounted.
//   • When the friend is currently typing, the subtitle is replaced by an
//     animated "typing..." line. The trust line returns the moment the
//     typing indicator clears.
//   • If the friend has zero reviews, the rating + star are suppressed and
//     only the count line is rendered ("120 Completed Transactions"). A
//     brand-new account showing a 0.0-star rating would be misleading.
//   • The verified ✓ trailing icon is shown only for users with role=VENDOR
//     and kycStatus=VERIFIED.
//
// While the metric is loading on first paint, we render a neutral placeholder
// ("…") rather than collapsing the row — keeping the header height stable
// avoids a jarring shift when the data arrives.
// =============================================================================
class _ChatHeaderTitle extends ConsumerWidget {
  final String friendshipId;
  final String username;
  final TeamBadge? badge;
  final bool isFriendTyping;
  final VoidCallback? onTrustTapped;

  const _ChatHeaderTitle({
    required this.friendshipId,
    required this.username,
    required this.badge,
    required this.isFriendTyping,
    this.onTrustTapped,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final state = ref.watch(chatTrustMetricsProvider(friendshipId));
    final metrics = state.metrics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (metrics?.isVerifiedVendor == true) ...[
              const SizedBox(width: 5),
              Tooltip(
                message: 'Verified vendor',
                child: Icon(
                  Icons.check_circle_outline,
                  color: colors.accent,
                  size: 14,
                ),
              ),
            ],
            if (badge case final badge?) ...[
              const SizedBox(width: 6),
              TeamBadgePill(
                badge,
                ink: colors.textPrimary,
                paper:
                    ChatToneScope.maybeOf(context)?.headerFill ??
                    colors.background,
              ),
            ],
          ],
        ),
        // The status line shows only when there is something real to say
        // (typing, or the trust line once it has loaded). With no data it
        // is hidden, never a dash or a placeholder, and the name sits
        // vertically centred beside the avatar.
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: !isFriendTyping && metrics == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 1),
                  // Phase UI-7: trust line is tappable when onTrustTapped
                  // is set. We consume the tap with HitTestBehavior.opaque
                  // so it doesn't bubble up to the title's parent
                  // GestureDetector (which routes to the full Chat Profile
                  // vault screen).
                  child: GestureDetector(
                    key: const ValueKey('chat_header_status'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onTrustTapped,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, anim) =>
                          FadeTransition(opacity: anim, child: child),
                      child: isFriendTyping
                          ? Text(
                              'typing…',
                              key: const ValueKey('typing'),
                              style: TextStyle(
                                color: colors.accent,
                                fontSize: 11,
                                fontStyle: FontStyle.italic,
                              ),
                            )
                          : _buildTrustLine(metrics!, colors),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTrustLine(ChatTrustMetrics metrics, AzamanColors colors) {
    final children = <Widget>[];

    if (metrics.rating != null) {
      children.addAll([
        Icon(Icons.star_outline, color: colors.warning, size: 12),
        const SizedBox(width: 2),
        Text(
          metrics.rating!.toStringAsFixed(1),
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          width: 2,
          height: 2,
          decoration: BoxDecoration(
            color: colors.textTertiary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
      ]);
    }

    final count = metrics.completedTransactions;
    final countLabel = count == 1
        ? '1 Completed Transaction'
        : '$count Completed Transactions';

    children.add(
      Flexible(
        child: Text(
          countLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );

    return Row(
      key: const ValueKey('trust-line'),
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

/// What an empty conversation says, instead of a blank ground: a failed
/// first load is named as a failure, not shown as "no messages".
class ChatEmptyHint extends StatelessWidget {
  const ChatEmptyHint({
    super.key,
    required this.ink,
    required this.name,
    required this.failed,
  });

  final Color ink;
  final String name;
  final bool failed;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Text(
        failed
            ? "Couldn't load this chat. Check your connection and reopen it."
            : 'No messages yet. Say hello to $name.',
        key: const ValueKey('chat-empty-hint'),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: ink.withValues(alpha: 0.75),
          fontSize: 15,
          height: 1.35,
        ),
      ),
    ),
  );
}
