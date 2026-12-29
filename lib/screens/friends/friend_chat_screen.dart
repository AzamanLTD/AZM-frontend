// =============================================================================
// AZAMAN V3 — FRIEND CHAT SCREEN
//
// Real-time messaging with a friend. Supports text messages and special
// transfer message types (sent, request, completed, declined).
// Socket integration for live messaging and typing indicators.
// =============================================================================

import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/external_payments/chat_request_context.dart';
import 'package:azaman/providers/notification_provider.dart'
    show moneyNotificationsProvider;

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
import 'package:azaman/screens/tickets/ticket_workspace_screen.dart';
import 'package:azaman/screens/tickets/ticket_create_sheet.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/screens/friends/transfer_modal.dart';
import 'package:azaman/screens/send_money_screen.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/providers/presence_provider.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/safety/blocked_chat_bar.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';
import 'package:azaman/widgets/chat_money_card.dart';
import 'package:azaman/widgets/disappearing_message_timer_sheet.dart';
import 'package:azaman/widgets/group_chat/group_note_line.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/typing_indicator_bubble.dart';
import 'package:azaman/widgets/top_edge_fade.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat_date_header.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/chat/chat_conversation_header.dart';
import 'package:azaman/widgets/chat/chat_finder.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat/chat_recap.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat/chat_unsent_actions.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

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

  /// The message to go to as soon as the chat shows.
  final String? messageId;

  const FriendChatScreen({
    super.key,
    required this.friendshipId,
    required this.friendUsername,
    required this.friendId,
    this.startAction,
    this.messageId,
  });

  @override
  ConsumerState<FriendChatScreen> createState() => _FriendChatScreenState();
}

class _FriendChatScreenState extends ConsumerState<FriendChatScreen>
    with WidgetsBindingObserver {
  ChatMessage? _replyTo;
  final FocusNode _composerFocus = FocusNode();
  String? _editingId;
  final ScrollController _scrollController = ScrollController();
  final ChatFinder _finder = ChatFinder();
  final FriendService _service = FriendService();

  bool _friendTyping = false;
  // Phase UI-4 (2026-05-26): Tickets Engine — counterparty presence banner.
  // When the friend opens any ticket workspace under this friendship, the
  // server emits `ticket_presence_update` with `viewing: true`. We render
  // a soft banner above the input bar; cleared on `viewing: false` or
  // after a 60-second idle timeout.
  String? _ticketPresenceTicketId;
  Timer? _presenceTimeout;

  Timer? _typingTimer;

  /// The friend as the friends list has them, until the chat itself answers.
  ChatPeer? _listed;

  ChatContextParams get _chat => ChatContextParams(
    context: ChatContext.friend,
    contextId: widget.friendshipId,
  );

  // PR #165 review finding 3 — SCOPED socket listener lifecycle. The
  // chat screen stores the EXACT callbacks it registered so dispose can
  // remove ONLY them (`socket.off(event, handler)`). A bare
  // `socket.off(event)` would also strip FriendProvider's own
  // `friend_message` listener (shared unread/message state) and any other
  // component's listener — one closed chat screen must never deafen the
  // rest of the app.
  void Function(dynamic)? _onFriendTyping;
  void Function(dynamic)? _onTicketPresence;
  void Function(dynamic)? _onTicketStatus;

  /// What did not happen to a message, said in words.
  StreamSubscription<String>? _notices;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listed = ref.read(friendProvider).peerOf(widget.friendId);
    _setupSocketListeners();
    _finder.addListener(() {
      if (mounted) setState(() {});
    });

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

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _notices = ref
          .read(
            premiumChatProvider(
              ChatContextParams(
                context: ChatContext.friend,
                contextId: widget.friendshipId,
              ),
            ).notifier,
          )
          .notices
          .listen((notice) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(azMessage(notice));
          });
    });

    final at = widget.messageId;
    if (at != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goTo(at);
      });
    }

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
    _requestDraft.dispose();
    _composerFocus.dispose();
    _finder.dispose();
    _scrollController.dispose();
    _typingTimer?.cancel();
    _presenceTimeout?.cancel();
    _notices?.cancel();
    final socket = SocketService.instance.rawSocket;
    // Scoped removal: only the callbacks THIS screen registered come off.
    // Any other component's listener stays attached.
    if (socket != null) {
      if (_onFriendTyping != null) socket.off('friend_typing', _onFriendTyping);
      if (_onTicketPresence != null) {
        socket.off('ticket_presence_update', _onTicketPresence);
      }
      if (_onTicketStatus != null) {
        socket.off('ticket_status_changed', _onTicketStatus);
      }
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Messages can be missed while the phone keeps the app in the background,
  /// with or without a dropped connection.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _refreshRequests();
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

  /// Something was just added to this chat outside the composer: show it.
  void _showNew() =>
      unawaited(ref.read(premiumChatProvider(_chat).notifier).catchUp());

  /// Goes to one message, however old it is, and lights it up.
  void _goTo(String id) => unawaited(
    _finder.find(
      ref.read(premiumChatProvider(_chat).notifier),
      id,
      say: (words) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(azMessage(words));
      },
    ),
  );

  void _openSearch() {
    // NEW-A: canonical message-search route; the 'direct' scoping context
    // travels as extra so the location itself stays parameter-clean.
    context
        .push(
          AzRoutes.messageSearch(widget.friendshipId),
          extra: const {'conversationContext': 'direct'},
        )
        .then((result) {
          if (result is String && mounted) _goTo(result);
        });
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
      if (mounted) ref.read(friendProvider).chatRead(widget.friendshipId);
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
  // TRANSFER ACTIONS
  // ===========================================================================

  ChatRequestDraft _requestDraft = ChatRequestDraft();
  String? _freshRequest;
  bool _requestOpen = false;

  void _refreshRequests() {
    final account = ref.read(authProvider).user?.id;
    if (LaunchEdition.externalRecords &&
        account != null &&
        account.isNotEmpty &&
        widget.friendshipId.isNotEmpty) {
      ref.invalidate(chatRequestsProvider((account, widget.friendshipId)));
    }
  }

  void _resetRequest() {
    _requestDraft.dispose();
    _requestDraft = ChatRequestDraft();
    _freshRequest = null;
  }

  @override
  void didUpdateWidget(covariant FriendChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.friendshipId != widget.friendshipId ||
        oldWidget.friendId != widget.friendId) {
      _resetRequest();
    }
  }

  Future<void> _requestInPlace() async {
    final account = ref.read(authProvider).user?.id;
    if (account == null ||
        account.isEmpty ||
        _requestOpen ||
        ref.read(isBlockedProvider(widget.friendId))) {
      return;
    }
    _requestOpen = true;
    _composerFocus.unfocus();
    final draft = _requestDraft;
    try {
      final record = await showChatRequest(
        context,
        accountId: account,
        friendshipId: widget.friendshipId,
        friendName: widget.friendUsername,
        draft: draft,
      );
      if (!mounted ||
          draft != _requestDraft ||
          account != ref.read(authProvider).user?.id) {
        return;
      }
      if (record != null) {
        setState(() {
          _resetRequest();
          _freshRequest = record.id;
        });
      }
      _refreshRequests();
    } finally {
      _requestOpen = false;
    }
  }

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
      _showNew();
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
    if (LaunchEdition.externalRecords) {
      unawaited(_requestInPlace());
      return;
    }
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
        _showNew();
        ref.read(friendProvider).fetchFriends();
      }
    });
  }

  // ===========================================================================
  // TICKETS (Phase UI-4)
  // ===========================================================================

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
    avatarUrl:
        (ref.read(premiumChatProvider(_chat)).peer ?? _listed)?.pictureUrl,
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

  // ===========================================================================
  // REPLIES
  // ===========================================================================

  void _cancelEdit() => setState(() => _editingId = null);

  /// Quotes [m] above the composer and opens the keyboard.
  void _startReply(ChatMessage m) {
    if (_editingId != null) return;
    if (m.id.isEmpty) {
      // The server does not have this message yet, so a reply to it would
      // reach the friend without its quote.
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage('You can reply once this message has been sent.'),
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
    final params = _chat;
    final chatState = ref.watch(premiumChatProvider(params));
    final peer = chatState.peer ?? _listed;
    final presence = ref.watch(presenceProvider(widget.friendId));
    final online = presence?.online ?? peer?.isOnline == true;
    final myUserId =
        int.tryParse(
          ref.watch(authProvider.select((a) => a.user?.id)) ?? '0',
        ) ??
        0;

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

    final account = ref.watch(authProvider.select((a) => a.user?.id));
    if (LaunchEdition.externalRecords &&
        !blocked &&
        !moneyLocked &&
        account != null) {
      ref.listen(
        moneyNotificationsProvider.select(
          (rows) => rows
              .where((n) => n.actionPayload?['route'] == '/payment-requests')
              .firstOrNull
              ?.id,
        ),
        (_, next) {
          if (next != null) _refreshRequests();
        },
      );
    }
    ref.listen(authProvider.select((a) => a.user?.id), (_, _) {
      _resetRequest();
      setState(() {
        _replyTo = null;
        _editingId = null;
      });
    });
    final candidate = byId[_editingId];
    final editing =
        !blocked &&
            candidate != null &&
            candidate.isMe &&
            candidate.senderId == '$myUserId' &&
            !candidate.isDeleted &&
            !candidate.isExpired &&
            candidate.kind == MessageKind.text
        ? candidate
        : null;
    // An expired, deleted or blocked message cannot remain an edit target.
    // In particular it must not suppress replies or reopen on unblock.
    if (editing == null) _editingId = null;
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
                onBack: editing == null
                    ? () => Navigator.pop(context)
                    : _cancelEdit,
                onTitleTap: _openChatProfile,
                avatar: ChatAvatar(
                  imageUrl: peer?.pictureUrl,
                  name: widget.friendUsername,
                  size: 40,
                  showOnlineDot: online && !blocked,
                  isOnline: online && !blocked,
                  heroTag: 'avatar-${widget.friendId}',
                ),
                title: _ChatHeaderTitle(
                  friendshipId: widget.friendshipId,
                  username: widget.friendUsername,
                  badge: peer?.badge,
                  isFriendTyping:
                      !blocked &&
                      (_friendTyping || chatState.typingUserIds.isNotEmpty),
                  status: blocked
                      ? null
                      : presenceWords(presence, DateTime.now()),
                ),
                // The profile opens from the name and avatar.
                actions: [
                  ChatHeaderAction(
                    icon: HugeIconsStroke.search01,
                    tooltip: 'Search messages',
                    onTap: _openSearch,
                  ),
                  ChatHeaderAction(
                    icon: HugeIconsStroke.timer02,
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
                      Icon(HugeIconsStroke.view, color: c.accent, size: 16),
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
                              child: AzTurning(size: 28, color: tone.groundInk),
                            )
                          : chatState.messages.isEmpty
                          ? ChatEmptyHint(
                              ink: tone.groundInk,
                              name: widget.friendUsername,
                              failed: chatState.errorMessage != null,
                            )
                          : TopEdgeFade.bottom(
                              extent: _kComposerFade,
                              ground: tone.groundFill,
                              child: ChatMessageList(
                                controller: _scrollController,
                                messages: chatState.messages,
                                hasMore: chatState.hasMore,
                                tone: tone,
                                onNewestSeen: _onNewestSeen,
                                finder: _finder,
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
                                        _finder.lit != null &&
                                        (_finder.lit == msg.localId ||
                                            _finder.lit == msg.id),
                                    onQuoteTap: _goTo,
                                    message: asShown(msg),
                                    joinsOlder: ChatRun.joins(msg, prevMsg),
                                    joinsNewer: ChatRun.joins(
                                      msg,
                                      i > 0 ? chatState.messages[i - 1] : null,
                                    ),
                                    myUserId: myUserId,
                                    showAvatar: false,
                                    showSenderName: false,
                                    reactionNames: {
                                      if (!blocked &&
                                          widget.friendId > 0 &&
                                          myUserId > 0)
                                        widget.friendId: widget.friendUsername,
                                    },
                                    peerName: widget.friendUsername,
                                    peerAvatar: peer?.pictureUrl,
                                    onRequestAgain: _openRequestModal,
                                    onReply: (_) => _startReply(msg),
                                    onReact: (id, emoji) => ref
                                        .read(
                                          premiumChatProvider(params).notifier,
                                        )
                                        .reactToMessage(id, emoji),
                                    onEdit: (m) {
                                      if (!mounted ||
                                          blocked ||
                                          editing != null) {
                                        return;
                                      }
                                      setState(() => _editingId = m.id);
                                    },
                                    onDelete: (id) => id.isEmpty
                                        ? chat.discardMessage(msg.localId)
                                        : chat.deleteMessage(id),
                                    onRetry: retry,
                                  );
                                  final money = moneyOf(msg);
                                  if (msg.kind == MessageKind.system) {
                                    return Column(
                                      children: [
                                        if (showDateHeader)
                                          ChatDateHeader(date: msgDate),
                                        GroupNoteLine(
                                          text: groupNoteText(
                                            msg,
                                            group: null,
                                            myUserId: '$myUserId',
                                          ),
                                        ),
                                      ],
                                    );
                                  }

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
                                          onStar: chat.toggleStar,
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

              if (LaunchEdition.externalRecords &&
                  !blocked &&
                  !moneyLocked &&
                  account != null &&
                  account.isNotEmpty &&
                  widget.friendshipId.isNotEmpty)
                ChatRequestContext(
                  key: ValueKey((account, widget.friendshipId)),
                  friendshipId: widget.friendshipId,
                  accountId: account,
                  friendName: widget.friendUsername,
                  freshId: _freshRequest,
                ),
              if (chatState.typingUserIds.isNotEmpty && !blocked)
                TypingBubble(colors: c),

              if (blocked)
                BlockedChatBar(person: _friendAsPerson, tone: tone)
              else
                PremiumChatInput(
                  key: ValueKey((myUserId, widget.friendId)),
                  focusNode: _composerFocus,
                  editBar: editing == null
                      ? null
                      : _DirectEditBar(
                          key: ValueKey((
                            myUserId,
                            widget.friendshipId,
                            editing.id,
                          )),
                          message: editing,
                          colors: c,
                          onClose: _cancelEdit,
                          onSave: (text) => ref
                              .read(premiumChatProvider(params).notifier)
                              .editMessage(editing.id, text),
                        ),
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
                  onSendFile: (file) {
                    ref
                        .read(premiumChatProvider(params).notifier)
                        .sendFile(
                          file,
                          replyToId: replyTo?.id,
                          replyToText: replyTo == null
                              ? null
                              : ChatMoneyEvent.of(replyTo)?.label ??
                                    replyTo.quoteText,
                          replyToSenderName: replyTo == null
                              ? null
                              : _senderNameOf(replyTo),
                        );
                    if (replyTo != null) setState(() => _replyTo = null);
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
}

class _DirectEditBar extends StatefulWidget {
  const _DirectEditBar({
    super.key,
    required this.message,
    required this.colors,
    required this.onSave,
    required this.onClose,
  });

  final ChatMessage message;
  final AzamanColors colors;
  final Future<bool> Function(String) onSave;
  final VoidCallback onClose;

  @override
  State<_DirectEditBar> createState() => _DirectEditBarState();
}

class _DirectEditBarState extends State<_DirectEditBar> {
  late final _text = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.message.text,
      selection: TextSelection.collapsed(offset: widget.message.text.length),
    ),
  );
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _text.text.trim();
    if (_saving || value.isEmpty || value == widget.message.text.trim()) return;
    setState(() => _saving = true);
    final accepted = await widget.onSave(value);
    if (!mounted) return;
    if (accepted) {
      widget.onClose();
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onClose();
      },
      child: Row(
        children: [
          SizedBox.square(
            dimension: 48,
            child: IconButton(
              tooltip: _saving ? 'Close editor' : 'Cancel edit',
              icon: Icon(HugeIconsStroke.cancel01, color: colors.textSecondary),
              onPressed: widget.onClose,
            ),
          ),
          Expanded(
            child: TextField(
              key: const ValueKey('chat_inline_edit'),
              controller: _text,
              autofocus: true,
              readOnly: _saving,
              maxLines: 4,
              minLines: 1,
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: _saving ? 'Saving changes' : 'Edit message',
                filled: true,
                fillColor: colors.card,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
          SizedBox.square(
            dimension: 48,
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _text,
              builder: (_, value, _) {
                final text = value.text.trim();
                return IconButton(
                  tooltip: 'Save edit',
                  color: colors.accent,
                  icon: const Icon(HugeIconsStroke.tick02),
                  onPressed:
                      _saving ||
                          text.isEmpty ||
                          text == widget.message.text.trim()
                      ? null
                      : _save,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// CHAT HEADER TITLE: the name, and under it whether they are typing, here, or
// when they last were (services/privacyChoices.js on the server decides who may
// know). A vendor whose papers were checked has the tick.
// =============================================================================
class _ChatHeaderTitle extends ConsumerWidget {
  final String friendshipId;
  final String username;
  final TeamBadge? badge;
  final bool isFriendTyping;

  /// When they were last here; null when they do not show it.
  final String? status;

  const _ChatHeaderTitle({
    required this.friendshipId,
    required this.username,
    required this.badge,
    required this.isFriendTyping,
    this.status,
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
                  HugeIconsStroke.checkmarkCircle02,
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
        // The status line shows only when there is something real to say:
        // that they are typing, here, or when they last were. Else it is
        // hidden, never a dash, and the name sits centred beside the avatar.
        AnimatedSize(
          duration: AzMotion.duration(context, MotionTokens.standard),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: !isFriendTyping && status == null
              ? const SizedBox.shrink()
              : Padding(
                  key: const ValueKey('chat_header_status'),
                  padding: const EdgeInsets.only(top: 1),
                  child: AnimatedSwitcher(
                    duration: AzMotion.duration(context, MotionTokens.standard),
                    child: Text(
                      isFriendTyping ? 'typing…' : status!,
                      key: ValueKey(isFriendTyping ? 'typing' : status),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isFriendTyping
                            ? colors.accent
                            : colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
        ),
      ],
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
