import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/widgets/friends/open_person.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/widgets/chat/chat_edit_bar.dart';
import 'package:azaman/widgets/az_action_reveal.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/chat_drafts.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/screens/group_chat/group_profile_screen.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/screens/susu/susu_dashboard_screen.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/group_mention_bindings.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/widgets/typing_indicator_bubble.dart';
import 'package:azaman/widgets/disappearing_message_timer_sheet.dart';
import 'package:azaman/screens/chat/forward_dialog.dart';
import 'package:azaman/screens/friends/inline_friend_search.dart';
import 'package:azaman/widgets/liquid/liquid_dropdown_menu.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/azaman_button.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/chat/chat_conversation_header.dart';
import 'package:azaman/widgets/chat/chat_finder.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat/chat_day_navigator.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat/chat_unsent_actions.dart';
import 'package:azaman/widgets/group_chat/group_note_line.dart';
import 'package:azaman/widgets/group_chat/group_mentions.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class GroupChatScreen extends ConsumerStatefulWidget {
  final String groupId;

  /// The message to go to as soon as the chat shows.
  final String? messageId;

  const GroupChatScreen({super.key, required this.groupId, this.messageId});

  @override
  ConsumerState<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends ConsumerState<GroupChatScreen>
    with WidgetsBindingObserver {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  String? _myUserId;
  bool _inputHasText = false;

  // Mention Picker States
  final _editInput = TextEditingController();
  String? _editingId;
  bool _savingEdit = false;
  TextEditingController get _writing =>
      _editingId == null ? _input : _editInput;

  void _closeEdit() {
    setState(() {
      _editingId = null;
      _savingEdit = false;
      _showMentionPicker = false;
    });
    _editInput.clear();
  }

  bool _showMentionPicker = false;
  String _mentionFilter = '';

  // Reply States
  ChatMessage? _replyToMessage;

  StreamSubscription<String>? _notices;

  // Read mark: the message list, the end of the newest stored message in it,
  // and that message's id.
  final GlobalKey _listKey = GlobalKey();
  final GlobalKey _newestEndKey = GlobalKey();
  String? _newestId;
  bool _readCheckQueued = false;
  Animation<double>? _entrance;
  Animation<double>? _covering;
  Route<dynamic>? _route;
  final ChatFinder _finder = ChatFinder();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _myUserId = ref.read(authProvider).user?.id;
    _scrollController.addListener(_queueReadCheck);
    _finder.addListener(() {
      if (mounted) setState(() {});
    });
    final at = widget.messageId;
    if (at != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goTo(at);
      });
    }
    _input.addListener(_onInputChanged);
    _editInput.addListener(_onInputChanged);
    _input.addListener(() {
      final has = _input.text.trim().isNotEmpty;
      if (has != _inputHasText) setState(() => _inputHasText = has);
    });
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 200) {
        ref
            .read(
              premiumChatProvider(
                ChatContextParams(
                  context: ChatContext.group,
                  contextId: widget.groupId,
                ),
              ).notifier,
            )
            .loadMessages(loadMore: true);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // A notification can open a group before the inbox loads local names.
      if (_myUserId != null && ref.read(authProvider).user?.id == _myUserId) {
        final contacts = ref.read(friendProvider);
        if (!contacts.friendsRead &&
            contacts.friends.isEmpty &&
            !contacts.isLoading) {
          unawaited(contacts.fetchFriends());
        }
      }
      _notices = ref
          .read(
            premiumChatProvider(
              ChatContextParams(
                context: ChatContext.group,
                contextId: widget.groupId,
              ),
            ).notifier,
          )
          .notices
          .listen((notice) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(azMessage(notice));
          });
    });
  }

  /// Goes to one message, however old it is, and lights it up.
  void _goTo(String id) => unawaited(
    _finder.find(
      ref.read(
        premiumChatProvider(
          ChatContextParams(
            context: ChatContext.group,
            contextId: widget.groupId,
          ),
        ).notifier,
      ),
      id,
      say: (words) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(azMessage(words));
      },
    ),
  );

  bool _searching = false;

  void _closeSearch() {
    if (_searching) setState(() => _searching = false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = _route = ModalRoute.of(context);
    OpenConversations.entered(OpenConversations.group(widget.groupId), route);
    if (_entrance != route?.animation) {
      _entrance?.removeStatusListener(_onRouteMotion);
      _entrance = route?.animation?..addStatusListener(_onRouteMotion);
    }
    if (_covering != route?.secondaryAnimation) {
      _covering?.removeStatusListener(_onRouteMotion);
      _covering = route?.secondaryAnimation?..addStatusListener(_onRouteMotion);
    }
    _queueReadCheck();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _queueReadCheck();
    // Messages can be missed while the phone keeps the app in the background,
    // with or without a dropped connection.
    unawaited(
      ref
          .read(
            premiumChatProvider(
              ChatContextParams(
                context: ChatContext.group,
                contextId: widget.groupId,
              ),
            ).notifier,
          )
          .catchUp(),
    );
  }

  @override
  void didChangeMetrics() => _queueReadCheck();

  void _onRouteMotion(AnimationStatus _) => _queueReadCheck();

  bool _onIncomingSeen(List<String> ids) {
    final ownerId = _myUserId;
    final auth = ref.read(authProvider);
    final threadKey = OpenConversations.group(widget.groupId);
    if (ownerId == null ||
        ownerId.isEmpty ||
        !auth.isAuthenticated ||
        auth.sessionUnconfirmed ||
        auth.user?.id != ownerId ||
        !OpenConversations.isInFront(threadKey)) {
      return false;
    }
    final chat = ref.read(
      premiumChatProvider(
        ChatContextParams(
          context: ChatContext.group,
          contextId: widget.groupId,
        ),
      ),
    );
    if (chat.isLoading || chat.noLongerMember || chat.errorMessage != null) {
      return false;
    }
    unawaited(
      clearSeenChatPreviews(
        ref,
        ownerId: ownerId,
        threadKey: threadKey,
        messageIds: ids,
      ),
    );
    return true;
  }

  /// Check the read mark once the coming frame is laid out.
  void _queueReadCheck() {
    if (_readCheckQueued) return;
    _readCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readCheckQueued = false;
      if (!mounted || !_newestIsSeen()) return;
      ref
          .read(
            premiumChatProvider(
              ChatContextParams(
                context: ChatContext.group,
                contextId: widget.groupId,
              ),
            ).notifier,
          )
          .markGroupReadUpTo(_newestId!);
      if (ref.exists(groupListProvider)) {
        ref.read(groupListProvider.notifier).seen(widget.groupId);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Whether the member can see the newest stored message now: the app is in
  /// front, nothing covers this chat, and the end of that message is on screen.
  bool _newestIsSeen() {
    if (_newestId == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true ||
        _entrance?.isCompleted == false ||
        _covering?.isDismissed == false) {
      return false;
    }
    final end = _newestEndKey.currentContext?.findRenderObject();
    final list = _listKey.currentContext?.findRenderObject();
    if (end is! RenderBox ||
        list is! RenderBox ||
        !end.hasSize ||
        !list.hasSize) {
      return false;
    }
    final endY = end.localToGlobal(Offset.zero, ancestor: list).dy;
    // The list may rest a few pixels off its end, so allow a little under the
    // fold, but ask for a readable strip above it. A row kept alive off screen
    // has no position (NaN) and fails both comparisons.
    return endY <= list.size.height + 12 &&
        math.min(endY, list.size.height) >= 16;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    OpenConversations.left(OpenConversations.group(widget.groupId), _route);
    _notices?.cancel();
    _finder.dispose();
    _entrance?.removeStatusListener(_onRouteMotion);
    _covering?.removeStatusListener(_onRouteMotion);
    _editInput.dispose();
    _input.removeListener(_onInputChanged);
    _input.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final value = _writing.value;
    final range = GroupMentions.editing(value);
    final filter = range == null
        ? ''
        : value.text
              .substring(range.start + 1, value.selection.end)
              .toLowerCase();
    if (_showMentionPicker == (range != null) && _mentionFilter == filter) {
      return;
    }
    setState(() {
      _showMentionPicker = range != null;
      _mentionFilter = filter;
    });
  }

  void _insertMention(String username) {
    if (_savingEdit) return;
    _writing.value = GroupMentions.insert(_writing.value, username);
    setState(() => _showMentionPicker = false);
  }

  /// Opens the forward picker for [m]. Called after the menu has closed, so
  /// it uses the screen's context, not the bubble's.
  void _forward(ChatMessage m) {
    if (!mounted) return;
    ForwardDialog.show(context: context, messageId: m.id, fromContext: 'group');
  }

  /// Who sent [m]. Null when the message does not say.
  SafetyPerson? _senderOf(ChatMessage m) {
    final id = int.tryParse(m.senderId);
    if (id == null) return null;
    return SafetyPerson(
      id: id,
      name: m.senderUsername ?? '',
      avatarUrl: m.senderAvatar,
    );
  }

  void _report(ChatMessage m) {
    if (!mounted) return;
    showReportSheet(
      context,
      target: ReportTarget(ReportTargetType.groupMessage, m.id),
      reportWhat: 'this message',
      person: _senderOf(m),
    );
  }

  void _block(ChatMessage m) {
    final person = _senderOf(m);
    if (mounted && person != null) blockPerson(context, person);
  }

  bool _canBlock(ChatMessage m) {
    final person = _senderOf(m);
    return person != null && !ref.read(isBlockedProvider(person.id));
  }

  /// "ama is typing…", or null when nobody is.
  String? _typingLine(GroupSummary group, Set<String> typing) {
    final names = [
      for (final m in group.members)
        if (typing.contains('${m.userId}') && (m.name ?? '').isNotEmpty)
          m.name!,
    ];
    return switch (names) {
      [] => null,
      [final one] => '$one is typing…',
      [final one, final two] => '$one and $two are typing…',
      _ => '${names.length} people are typing…',
    };
  }

  // Legacy _send() and _sendMessage() have been removed. Sending is handled exclusively by PremiumChatInput via premiumChatProvider.

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final groupAsync = ref.watch(groupDetailProvider(widget.groupId));

    final tone = ChatTone.of(ref.watch(themeProvider));
    final params = ChatContextParams(
      context: ChatContext.group,
      contextId: widget.groupId,
    );
    final headerState = ref.watch(premiumChatProvider(params));
    final thread = ref.watch(premiumChatProvider(params).notifier);
    final group = groupAsync.valueOrNull;
    final savedName = group == null && ref.exists(offlineGroupsProvider)
        ? ref
              .watch(offlineGroupsProvider)
              .unwrapPrevious()
              .valueOrNull
              ?.where((g) => g.thread == widget.groupId)
              .firstOrNull
              ?.name
        : null;
    final currentMember = ref.watch(authProvider.select((a) => a.user?.id));
    final drafts = ref.watch(chatDraftsProvider);
    final selectedQuote = _replyToMessage;
    if (selectedQuote != null) {
      _replyToMessage = headerState.noLongerMember || currentMember != _myUserId
          ? null
          : headerState.messages
                .where(
                  (m) =>
                      m.id.isNotEmpty &&
                      m.id == selectedQuote.id &&
                      m.senderId == selectedQuote.senderId &&
                      !m.isDeleted &&
                      !m.isExpired,
                )
                .firstOrNull;
    }
    final editing =
        _editingId == null ||
            headerState.noLongerMember ||
            currentMember != _myUserId
        ? null
        : headerState.messages
              .where(
                (m) =>
                    m.id == _editingId &&
                    m.isMe &&
                    m.senderId == currentMember &&
                    !m.isDeleted &&
                    !m.isExpired &&
                    !m.isEncrypted &&
                    m.kind == MessageKind.text,
              )
              .firstOrNull;
    if (_editingId != null && editing == null) {
      _editingId = null;
      _savingEdit = false;
      _showMentionPicker = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editingId == null) _editInput.clear();
      });
    }
    void discardInput() {
      _closeEdit();
      _input.clear();
      setState(() {
        _showMentionPicker = false;
        _replyToMessage = null;
      });
    }

    ref.listen(chatDraftsProvider, (_, _) => discardInput());
    ref.listen(premiumChatProvider(params), (_, next) {
      if (next.noLongerMember) discardInput();
    });
    final mentionMembers =
        currentMember != null &&
            currentMember == _myUserId &&
            !headerState.noLongerMember &&
            !groupAsync.isLoading &&
            !groupAsync.hasError &&
            group?.id == widget.groupId
        ? group!.members
        : const <GroupMember>[];
    final contacts = mentionMembers.isEmpty
        ? const <int, String?>{}
        : ref.watch(mentionContactsProvider);
    final handles = GroupMentions.index(mentionMembers);
    final people = GroupMentions.profiles(mentionMembers, handles, contacts);
    MentionPerson? profile(GroupMember m) =>
        people[PersonName.handle(m.username).toLowerCase()];
    final byId = GroupMentions.boundProfiles(mentionMembers, contacts);
    MentionPerson? activePerson(int id) {
      if (!mounted ||
          currentMember == null ||
          currentMember != ref.read(authProvider).user?.id ||
          ref.read(premiumChatProvider(params)).noLongerMember) {
        return null;
      }
      final latest = ref.read(groupDetailProvider(widget.groupId));
      final group = latest.valueOrNull;
      if (latest.isLoading ||
          latest.hasError ||
          group == null ||
          group.id != widget.groupId) {
        return null;
      }
      return GroupMentions.boundProfiles(
        group.members,
        ref.read(mentionContactsProvider),
      )[id];
    }

    Future<void> preview(
      MentionPerson person, {
      int? id,
      String? legacy,
    }) async {
      final open = await AzamanSheet.showWhisper<bool>(
        context,
        builder: (sheet) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChatAvatar(name: person.name, imageUrl: person.photo, size: 72),
              const SizedBox(height: 12),
              personLabel(
                person.name,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              if (id != null)
                AzamanButton(
                  label: 'View profile',
                  size: AzamanButtonSize.large,
                  onPressed: () => Navigator.pop(sheet, true),
                )
              else
                Text(
                  'This older message can’t confirm who used $legacy at the time.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary),
                ),
            ],
          ),
        ),
      );
      if (!context.mounted || !mounted || open != true || id == null) return;
      final latest = activePerson(id);
      if (latest == null) return;
      if (id.toString() == currentMember) {
        pushWithVerticalTransition<void>(context, const ProfileScreen());
        return;
      }
      openPerson(context, userId: id, name: latest.name);
    }

    final reactionNames = <int, String>{
      if (currentMember != null &&
          currentMember == _myUserId &&
          !groupAsync.isLoading &&
          !groupAsync.hasError &&
          group?.id == widget.groupId)
        for (final member in group!.activeMembers)
          if (member.userId > 0 && member.name != null)
            member.userId: member.name!,
    };
    final activeMembers = group == null
        ? 0
        : group.members.where((m) => m.removedAt == null).length;

    final available =
        currentMember != null &&
        currentMember == _myUserId &&
        !headerState.noLongerMember &&
        group?.id == widget.groupId;
    final searching = _searching && available;
    bool current() =>
        mounted &&
        ref.read(authProvider).user?.id == _myUserId &&
        params.contextId == widget.groupId &&
        identical(thread, ref.read(premiumChatProvider(params).notifier)) &&
        !ref.read(premiumChatProvider(params)).noLongerMember;
    final page = AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (colors.isDark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: tone.groundFill,
        body: ChatToneScope(
          tone: tone,
          child: ChatConversationLayout(
            header: ChatConversationHeader(
              tone: tone,
              onBack: searching ? _closeSearch : () => Navigator.pop(context),
              onTitleTap: group == null || searching
                  ? null
                  : () async {
                      HapticFeedback.selectionClick();
                      final left = await pushWithVerticalTransition<bool>(
                        context,
                        GroupProfileScreen(groupId: widget.groupId),
                      );
                      if (left == true && context.mounted) {
                        Navigator.pop(context);
                      }
                    },
              avatar: searching
                  ? const SizedBox.shrink()
                  : group == null
                  ? const SizedBox(width: 40, height: 40)
                  : ChatAvatar(
                      imageUrl: group.avatarUrl,
                      circular: true,
                      name: group.name,
                      size: 40,
                    ),
              title: searching
                  ? InlineFriendSearch.group(
                      key: ValueKey((currentMember, widget.groupId)),
                      groupId: widget.groupId,
                      tone: tone,
                      canOpen: (id) => _searching && current() && id.isNotEmpty,
                      open: (id, valid) async {
                        final result = await thread.bringIn(id);
                        if (!context.mounted || !valid()) return;
                        if (result == FoundMessage.here) {
                          await WidgetsBinding.instance.endOfFrame;
                          if (valid()) _finder.show(id);
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            azMessage(
                              result == FoundMessage.gone
                                  ? 'That message is no longer here.'
                                  : 'Could not reach that message. Try again.',
                            ),
                          );
                        }
                      },
                    )
                  : group == null
                  ? savedName == null || headerState.noLongerMember
                        ? const SizedBox()
                        : Text(
                            savedName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: tone.header.textPrimary),
                          )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          group.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tone.header.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          _typingLine(group, headerState.typingUserIds) ??
                              (activeMembers == 1
                                  ? '1 member'
                                  : '$activeMembers members'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tone.header.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
              trailing: searching || !available
                  ? null
                  : Tooltip(
                      message: 'Chat options',
                      child: LiquidDropdownMenu(
                        colors: colors,
                        semanticLabel: 'Chat options',
                        size: 48,
                        onOpening: () => FocusScope.of(context).unfocus(),
                        trigger: DecoratedBox(
                          decoration: BoxDecoration(
                            color: tone.chipFill,
                            shape: BoxShape.circle,
                          ),
                          child: SizedBox.square(
                            dimension: 40,
                            child: Icon(
                              HugeIconsStroke.moreVertical,
                              size: 19,
                              color: tone.header.textPrimary,
                            ),
                          ),
                        ),
                        items: [
                          LiquidDropdownItem(
                            icon: HugeIconsStroke.search01,
                            label: 'Search messages',
                            onTap: () {
                              if (current()) setState(() => _searching = true);
                            },
                          ),
                          LiquidDropdownItem(
                            icon: HugeIconsStroke.timer02,
                            label: headerState.disappearAfterSeconds != null
                                ? 'Disappearing: ${headerState.disappearLabel}'
                                : 'Disappearing messages',
                            onTap: () {
                              if (current()) {
                                showDisappearTimerSheet(context, params);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
            ),
            children: [
              _SusuBanner(groupId: widget.groupId),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Builder(
                        builder: (ctx) {
                          final params = ChatContextParams(
                            context: ChatContext.group,
                            contextId: widget.groupId,
                          );
                          final chatState = ref.watch(
                            premiumChatProvider(params),
                          );

                          // A message still being sent has no server id, so
                          // the mark goes to the newest stored one.
                          final newest = chatState.messages.indexWhere(
                            (m) => m.id.isNotEmpty,
                          );
                          _newestId = newest < 0
                              ? null
                              : chatState.messages[newest].id;
                          _queueReadCheck();

                          if (chatState.readingPhone &&
                              chatState.messages.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          if (chatState.isLoading &&
                              chatState.messages.isEmpty) {
                            return Center(
                              child: CircularProgressIndicator(
                                color: tone.groundInk,
                                strokeWidth: 2,
                              ),
                            );
                          }

                          if (chatState.messages.isEmpty &&
                              chatState.errorMessage != null) {
                            return chatState.noLongerMember
                                ? const SizedBox.shrink()
                                : _LoadFailed(
                                    tone: tone,
                                    onRetry: () => ref
                                        .read(
                                          premiumChatProvider(params).notifier,
                                        )
                                        .loadMessages(),
                                  );
                          }

                          if (chatState.messages.isEmpty) {
                            return Center(
                              child: Text(
                                'No messages here yet.',
                                style: TextStyle(
                                  color: tone.groundSoftInk,
                                  fontSize: 13,
                                ),
                              ),
                            );
                          }

                          return ChatMessageList(
                            scrollKey: _listKey,
                            onIncomingSeen: _onIncomingSeen,
                            controller: _scrollController,
                            messages: chatState.messages,
                            hasMore: chatState.hasMore,
                            finder: _finder,
                            onLoadDayPage: () =>
                                loadEarlierChatDay(ref, params),
                            historyFailed:
                                chatState.errorMessage != null &&
                                !chatState.hasMore,
                            tone: tone,
                            physics: const BouncingScrollPhysics(),
                            // The top gap clears the pinned date, so the oldest card
                            // is never drawn under it.
                            padding: const EdgeInsets.fromLTRB(4, 52, 4, 8),
                            itemBuilder: (context, i) {
                              final msg = chatState.messages[i];
                              final chat = ref.read(
                                premiumChatProvider(params).notifier,
                              );
                              // Marks where this message ends; no size.
                              final end = SizedBox.shrink(
                                key: i == newest ? _newestEndKey : null,
                              );
                              if (msg.kind == MessageKind.susuEvent) {
                                return Column(
                                  children: [
                                    _SusuEventCard(
                                      message: msg,
                                      colors: colors,
                                    ),
                                    end,
                                  ],
                                );
                              }
                              final prevMsg = i < chatState.messages.length - 1
                                  ? chatState.messages[i + 1]
                                  : null;

                              if (msg.kind == MessageKind.system) {
                                return Column(
                                  children: [
                                    GroupNoteLine(
                                      text: groupNoteText(
                                        msg,
                                        group: group,
                                        myUserId: _myUserId,
                                      ),
                                    ),
                                    end,
                                  ],
                                );
                              }

                              return Column(
                                children: [
                                  ChatForwardScope(
                                    key: ValueKey('forward-${msg.localId}'),
                                    onForward: _forward,
                                    onStar: chat.toggleStar,
                                    child: ChatSafetyScope(
                                      onReport: _report,
                                      onBlock: _block,
                                      canBlock: _canBlock,
                                      child: GroupMentions(
                                        people: people,
                                        handles: handles,
                                        byId: byId,
                                        onOpen: (id, _) {
                                          final person = activePerson(id);
                                          if (person != null) {
                                            preview(person, id: id);
                                          }
                                        },
                                        onLegacyPreview: (person, token) =>
                                            preview(person, legacy: token),
                                        bindings:
                                            msg.forwardedFromUser != null ||
                                                msg.isDeleted ||
                                                msg.isEncrypted ||
                                                msg.isExpired
                                            ? const <String, int>{}
                                            : groupMentionBindings(
                                                msg.metadata,
                                              ),
                                        sentAt: msg.timestamp,
                                        child: PremiumMessageBubble(
                                          mediaThread: params,
                                          key: ValueKey(msg.localId),
                                          message: msg,
                                          isHighlighted:
                                              _finder.lit != null &&
                                              (_finder.lit == msg.localId ||
                                                  _finder.lit == msg.id),
                                          onQuoteTap: _goTo,
                                          joinsOlder: ChatRun.joins(
                                            msg,
                                            prevMsg,
                                          ),
                                          joinsNewer: ChatRun.joins(
                                            msg,
                                            i > 0
                                                ? chatState.messages[i - 1]
                                                : null,
                                          ),
                                          reactionNames: reactionNames,
                                          myUserId:
                                              int.tryParse(
                                                currentMember ?? '0',
                                              ) ??
                                              0,
                                          showAvatar: true,
                                          showSenderName: true,
                                          onSenderTap: (m) {
                                            final id = int.tryParse(m.senderId);
                                            if (id == null) return;
                                            final person = activePerson(id);
                                            if (person != null) {
                                              preview(person, id: id);
                                            }
                                          },
                                          onReply: (m) => setState(
                                            () => _replyToMessage = m,
                                          ),
                                          onReact: (id, emoji) => ref
                                              .read(
                                                premiumChatProvider(
                                                  params,
                                                ).notifier,
                                              )
                                              .reactToMessage(id, emoji),
                                          onEdit: (m) {
                                            if (_savingEdit ||
                                                m.isExpired ||
                                                m.isDeleted ||
                                                !m.isMe ||
                                                m.isEncrypted) {
                                              return;
                                            }
                                            setState(() {
                                              _editingId = m.id;
                                              _showMentionPicker = false;
                                            });
                                            _editInput.value = TextEditingValue(
                                              text: m.text,
                                              selection:
                                                  TextSelection.collapsed(
                                                    offset: m.text.length,
                                                  ),
                                            );
                                          },
                                          onDelete: (id) => id.isEmpty
                                              ? chat.discardMessage(msg.localId)
                                              : chat.deleteMessage(id),
                                          onRetry: () =>
                                              chat.retryMessage(msg.localId),
                                        ),
                                      ),
                                    ),
                                  ),
                                  ChatUnsentActions(
                                    message: msg,
                                    tone: tone,
                                    reason: chat.failureReason(msg.localId),
                                    onRetry: () =>
                                        chat.retryMessage(msg.localId),
                                    onDelete: () =>
                                        chat.discardMessage(msg.localId),
                                  ),
                                  end,
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: ChatToneBlend(tone: tone),
                    ),
                  ],
                ),
              ),

              Builder(
                builder: (ctx) {
                  final chatState = ref.watch(
                    premiumChatProvider(
                      ChatContextParams(
                        context: ChatContext.group,
                        contextId: widget.groupId,
                      ),
                    ),
                  );
                  if (chatState.typingUserIds.isNotEmpty) {
                    return TypingBubble(colors: colors);
                  }
                  return const SizedBox();
                },
              ),

              if (_showMentionPicker &&
                  !_savingEdit &&
                  !headerState.noLongerMember)
                groupAsync.when(
                  loading: () => const SizedBox(),
                  error: (_, __) => const SizedBox(),
                  data: (g) {
                    if (g == null) return const SizedBox();
                    final filtered = g.members
                        .where(
                          (m) =>
                              m.removedAt == null &&
                              '${m.userId}' != _myUserId &&
                              profile(m) != null &&
                              '${profile(m)!.name} ${m.name} ${m.username}'
                                  .toLowerCase()
                                  .contains(_mentionFilter),
                        )
                        .toList();
                    if (filtered.isEmpty) return const SizedBox();
                    return AzActionReveal(
                      child: Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          color: tone.incomingFill,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        constraints: BoxConstraints(
                          maxHeight:
                              ((MediaQuery.sizeOf(context).height -
                                          MediaQuery.viewInsetsOf(
                                            context,
                                          ).bottom) *
                                      .28)
                                  .clamp(60.0, 210.0),
                        ),
                        child: ListView.builder(
                          key: ValueKey(_mentionFilter),
                          primary: false,
                          shrinkWrap: true,
                          itemCount: filtered.length,
                          itemBuilder: (_, index) {
                            final m = filtered[index];
                            return InkWell(
                              onTap: () => _insertMention(m.username!),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    ChatAvatar(
                                      name: profile(m)!.name,
                                      imageUrl: profile(m)!.photo,
                                      size: 32,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: NameWithTeamBadge(
                                        badge: m.badge,
                                        ink: tone.incomingInk,
                                        paper: tone.incomingFill,
                                        name: personLabel(
                                          profile(m)!.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: colors.textPrimary,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    // What the tap writes.
                                    Flexible(
                                      child: Text(
                                        '@${m.username}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: tone.incomingInk.withValues(
                                            alpha: 0.7,
                                          ),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    if (m.role == 'ADMIN') ...[
                                      const SizedBox(width: 8),
                                      GroupAdminMark(
                                        color: tone.incomingInk.withValues(
                                          alpha: 0.7,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),

              Builder(
                builder: (ctx) {
                  final params = ChatContextParams(
                    context: ChatContext.group,
                    contextId: widget.groupId,
                  );
                  if (headerState.noLongerMember) {
                    return _NotAMember(tone: tone);
                  }
                  final quoted = _replyToMessage;
                  Future<bool> queueFile(
                    ChatFileToSend file,
                    bool first,
                  ) async {
                    if (!mounted ||
                        currentMember == null ||
                        currentMember != _myUserId ||
                        currentMember != ref.read(authProvider).user?.id ||
                        widget.groupId != params.contextId ||
                        !identical(
                          thread,
                          ref.read(premiumChatProvider(params).notifier),
                        ) ||
                        ref.read(premiumChatProvider(params)).noLongerMember ||
                        (first && quoted?.id != _replyToMessage?.id)) {
                      return false;
                    }
                    final quote = first ? quoted : null;
                    final writing = thread.sendFile(
                      file,
                      replyToId: quote?.id,
                      replyToText: quote?.replySnippet,
                      replyToSenderName: quote?.senderUsername,
                    );
                    if (quote != null) setState(() => _replyToMessage = null);
                    await writing;
                    return true;
                  }

                  return PremiumChatInput(
                    key: ValueKey((currentMember, widget.groupId)),
                    controller: _input,
                    editBar: editing == null
                        ? null
                        : ChatEditBar(
                            key: ValueKey((
                              currentMember,
                              widget.groupId,
                              editing.id,
                            )),
                            controller: _editInput,
                            message: editing,
                            colors: colors,
                            onClose: _closeEdit,
                            onSaving: (saving) =>
                                setState(() => _savingEdit = saving),
                            onSave: (text) async {
                              if (!mounted ||
                                  currentMember !=
                                      ref.read(authProvider).user?.id ||
                                  _editingId != editing.id ||
                                  widget.groupId != params.contextId ||
                                  !identical(
                                    thread,
                                    ref.read(
                                      premiumChatProvider(params).notifier,
                                    ),
                                  ) ||
                                  ref
                                      .read(premiumChatProvider(params))
                                      .noLongerMember ||
                                  editing.isExpired) {
                                return false;
                              }
                              return thread.editMessage(editing.id, text);
                            },
                          ),
                    draft: _myUserId == currentMember
                        ? thread.draftFor(drafts)
                        : null,
                    canSendText: () =>
                        mounted &&
                        currentMember != null &&
                        currentMember == _myUserId &&
                        currentMember == ref.read(authProvider).user?.id &&
                        widget.groupId == params.contextId &&
                        identical(
                          thread,
                          ref.read(premiumChatProvider(params).notifier),
                        ) &&
                        thread.canQueueText,
                    focusNode: _focusNode,
                    replyTo: _replyToMessage,
                    onClearReply: () => setState(() => _replyToMessage = null),
                    onSendText: (text) {
                      ref
                          .read(premiumChatProvider(params).notifier)
                          .sendTextMessage(
                            text,
                            replyToId: _replyToMessage?.id,
                            replyToText: _replyToMessage?.replySnippet,
                            replyToSenderName: _replyToMessage?.senderUsername,
                          );
                      setState(() => _replyToMessage = null);
                    },
                    onSendSticker: !params.allowsStickers
                        ? null
                        : (assetPath) {
                            final replyTo = _replyToMessage;
                            final sent = ref
                                .read(premiumChatProvider(params).notifier)
                                .sendSticker(
                                  assetPath,
                                  replyToId: replyTo?.id,
                                  replyToText: replyTo?.replySnippet,
                                  replyToSenderName: replyTo?.senderUsername,
                                );
                            if (sent && replyTo != null) {
                              setState(() => _replyToMessage = null);
                            }
                          },
                    onSendFile: (file) => queueFile(file, true),
                    onQueueDocument: queueFile,
                    onTypingChanged: (isTyping) => ref
                        .read(premiumChatProvider(params).notifier)
                        .sendTyping(isTyping),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && searching) _closeSearch();
      },
      child: page,
    );
  }
}

/// The messages could not be read: said as that, never as an empty chat.
class _LoadFailed extends StatelessWidget {
  final ChatTone tone;
  final VoidCallback onRetry;
  const _LoadFailed({required this.tone, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          "Couldn't load this chat.",
          style: TextStyle(color: tone.groundInk, fontSize: 15),
        ),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(
            minimumSize: const Size(88, 44),
            foregroundColor: tone.groundInk,
          ),
          child: const Text('Try again'),
        ),
      ],
    ),
  );
}

/// In place of the composer for someone who left or was removed.
class _NotAMember extends StatelessWidget {
  final ChatTone tone;
  const _NotAMember({required this.tone});

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      child: Text(
        kNoLongerInGroup,
        textAlign: TextAlign.center,
        style: TextStyle(color: tone.groundInk, fontSize: 14),
      ),
    ),
  );
}

class _SusuEventCard extends StatelessWidget {
  final ChatMessage message;
  final AzamanColors colors;
  const _SusuEventCard({required this.message, required this.colors});
  @override
  Widget build(BuildContext context) {
    final meta = message.metadata ?? {};
    final type = meta['type']?.toString() ?? 'SUSU_EVENT';
    final icon = type == 'SUSU_PAYOUT'
        ? '💸'
        : type == 'SUSU_CYCLE_COMPLETE'
        ? '🏆'
        : '✅';
    final label = meta['label']?.toString() ?? type.replaceFirst('_', ' ');
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 32),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color:
              ChatToneScope.maybeOf(context)?.systemFill ??
              colors.accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(icon, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color:
                    ChatToneScope.maybeOf(context)?.groundInk ?? colors.accent,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SusuBanner extends ConsumerWidget {
  final String groupId;
  const _SusuBanner({required this.groupId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final statusAsync = ref.watch(susuInitiationStatusProvider(groupId));
    final init = statusAsync.valueOrNull;
    if (init == null || init.susuGroupId == null) return const SizedBox();

    if (init.isActive) {
      return GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          pushWithVerticalTransition(
            context,
            MoneyRouteGuard(
              child: SusuDashboardScreen(susuId: init.susuGroupId!),
            ),
          );
        },
        child: Container(
          color: colors.accent.withValues(alpha: 0.1),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Row(
            children: [
              Icon(HugeIconsStroke.charity, color: colors.accent, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Active Susu cycle in progress',
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                HugeIconsStroke.arrowRight01,
                color: colors.accent,
                size: 16,
              ),
            ],
          ),
        ),
      );
    }
    return const SizedBox();
  }
}
