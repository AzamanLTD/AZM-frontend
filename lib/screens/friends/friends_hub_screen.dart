import 'package:azaman/providers/hide_archive_provider.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:azaman/theme/print_field.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/contacts_screen.dart';
import 'package:azaman/screens/story_viewer_screen.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/rive/az_rive_loaders.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/chat/people_sheet.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:azaman/widgets/premium_glass_container.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/load_failed_state.dart';
import 'package:azaman/widgets/inbox/inbox_swipe_row.dart';
import 'package:azaman/widgets/send/recipient_selector_sheet.dart';
import 'package:azaman/screens/group_chat/group_create_screen.dart';
import 'package:azaman/widgets/inbox/search_friendship.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/widgets/friends/add_friend_sheet.dart';
import 'package:azaman/widgets/inbox/inbox_row.dart';
import 'package:azaman/widgets/inbox/inbox_search_results.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';
import 'context_inbox.dart';
import 'package:azaman/screens/settings/work_card.dart'
    show workEntriesProvider;
import 'package:azaman/work/team_chat.dart' show WorkUnreadLabel, withUnread;
import 'package:azaman/widgets/stories/inbox_story_rail_sliver.dart';
import 'package:azaman/widgets/stories/story_morph_overlay.dart';
import 'package:azaman/widgets/stories/story_rail_compact.dart';
import 'package:azaman/widgets/stories/story_rail_slot.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart'
    show StoryRailMetrics, StoryRailStrip, StoryPersonActions;
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/business_chats/business_unread.dart';
import 'package:azaman/widgets/notification_pull_down.dart';
import 'package:azaman/widgets/stories/story_rail_snap_physics.dart';
import 'package:azaman/router/back_layers.dart';

class FriendsHubScreen extends ConsumerStatefulWidget {
  const FriendsHubScreen({
    super.key,
    this.showRequests = false,
    this.inShell = false,
  });

  /// Opens the friend requests once the screen shows (a friend-request
  /// notification lands here).
  final bool showRequests;

  /// The Chat tab: the bottom bar has the People circle then. Opened as a page
  /// of its own there is no such bar, and the header has it.
  final bool inShell;

  @override
  ConsumerState<FriendsHubScreen> createState() => _FriendsHubScreenState();
}

class _FriendsHubScreenState extends ConsumerState<FriendsHubScreen>
    with WidgetsBindingObserver {
  // Keep preference notices on this tab, even if the save finishes after a
  // conversation opens. The tab's own state survives shell motion changes.
  final _notices = GlobalKey<ScaffoldMessengerState>();
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  int _channel = 0;

  /// Work (1) and Marketplace (2) rows, reached for pull to refresh.
  final _contextInboxes = {
    1: GlobalKey<ContextInboxState>(debugLabel: 'inbox_work'),
    2: GlobalKey<ContextInboxState>(debugLabel: 'inbox_marketplace'),
  };

  _KeyboardProofLayout? _layout;

  /// One scroll owner for rail + rows (Overhaul 04 §2).
  ///
  /// UX pass C: the rail is OPEN BY DEFAULT. The rail is a fixed-extent
  /// sliver before the center, so its open detent is the compile-time
  /// `-StoryRailMetrics.height` — starting the position THERE (instead of
  /// post-frame jumping to `minScrollExtent`) means the FIRST painted
  /// frame already shows the open rail: no visible initial-position jump.
  final ScrollController _inboxScroll = ScrollController(
    initialScrollOffset: -StoryRailMetrics.height,
  );
  static const _centerKey = ValueKey('inbox_center');

  /// The open story row's horizontal scroll, read by the story morph so a
  /// flight starts from where an avatar really is.
  final ScrollController _railHScroll = ScrollController();

  /// Flips on open/closed transitions only (never per frame) so the compact
  /// strip's live region announces "Stories shown/hidden" exactly once.
  /// Starts OPEN — the rail's default state (UX pass C).
  final ValueNotifier<bool> _railOpenNotifier = ValueNotifier<bool>(true);

  /// The title's place, where the collapsed stories sit; and the row right
  /// under it, where they open. The story morph flies between the two.
  final GlobalKey _titleSlotKey = GlobalKey(debugLabel: 'inbox_title_slot');
  final GlobalKey _railSlotKey = GlobalKey(debugLabel: 'inbox_story_slot');

  /// The one row left open by a swipe; opening another closes it.
  final ValueNotifier<String?> _openRow = ValueNotifier<String?>(null);

  double _personalOffset = 0;
  Offset? _pullStart;
  final _pullDistance = ValueNotifier<double>(0);

  void _toggleArchiveView() {
    if (_isSearching) _toggleSearch();
    _openRow.value = null;
    if (!_showArchived && _inboxScroll.hasClients) {
      _personalOffset = _inboxScroll.offset;
    }
    setState(() => _showArchived = !_showArchived);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_inboxScroll.hasClients || _channel != 0) return;
      final position = _inboxScroll.position;
      final target = _showArchived ? position.minScrollExtent : _personalOffset;
      _inboxScroll.jumpTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inboxScroll.addListener(_onInboxScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(friendProvider).refreshAll();
      if (widget.showRequests) _openPeople();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = View.of(context);
    if (_layout?.view != view) _layout = _KeyboardProofLayout(view);
  }

  /// Messages can be missed while the phone keeps the app in the background,
  /// with or without a dropped connection.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(ref.read(friendProvider).catchUp());
    unawaited(ref.read(groupListProvider.notifier).catchUp());
  }

  /// The rows need to know how much of them the keyboard covers.
  @override
  void didChangeMetrics() {
    if (mounted && _isSearching) setState(() {});
  }

  /// Room under the last row for the nav band, or for the keyboard over it.
  /// The keyboard is read from the view: the scaffolds above take it out of
  /// the MediaQuery.
  double _bottomClearance(BuildContext context) {
    final view = View.of(context);
    final keyboard = _isSearching
        ? view.viewInsets.bottom / view.devicePixelRatio
        : 0.0;
    return math.max(navBandClearance(context), keyboard) + kNavBandGap;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pullDistance.dispose();
    _searchController.dispose();
    _inboxScroll.removeListener(_onInboxScroll);
    _inboxScroll.dispose();
    _railHScroll.dispose();
    _railOpenNotifier.dispose();
    _openRow.dispose();
    super.dispose();
  }

  bool get _railOpen {
    if (!_inboxScroll.hasClients) return false;
    final pos = _inboxScroll.position;
    if (!pos.hasContentDimensions || !pos.hasPixels) return false;
    return pos.minScrollExtent < 0 && pos.pixels <= pos.minScrollExtent + 0.5;
  }

  void _onInboxScroll() {
    final open = _railOpen;
    if (open != _railOpenNotifier.value) _railOpenNotifier.value = open;
  }

  void _openRail() {
    if (!_inboxScroll.hasClients) return;
    final pos = _inboxScroll.position;
    if (!pos.hasContentDimensions) return;
    final target = pos.minScrollExtent;
    if (target >= 0) return;
    if (!AzMotion.of(context).travel) {
      _inboxScroll.jumpTo(target);
      return;
    }
    _inboxScroll.animateTo(
      target,
      duration: MotionTokens.emphasized,
      curve: MotionTokens.enter,
    );
  }

  void _toggleSearch() {
    HapticFeedback.selectionClick();
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
        ref.read(friendProvider).clearSearch();
      }
    });
  }

  void _onSearchChanged(String query) {
    setState(() {});
    // Work and Marketplace narrow the rows already on the device.
    if (_channel == 0) ref.read(friendProvider).searchUsers(query);
  }

  void _selectChannel(int index) {
    if (index == _channel) return;
    if (_isSearching) _toggleSearch();
    _openRow.value = null;
    // The header and the rail stay as they are; the new rows start at the top.
    if (_inboxScroll.hasClients && _inboxScroll.offset > 0) {
      _inboxScroll.jumpTo(0);
    }
    setState(() {
      _showArchived = false;
      _channel = index;
    });
  }

  Future<void> _pickAndCreateStory() async {
    // NEW-A: the whole camera → editor → creation chain now lives in the
    // router (/story-camera owns it); this screen just enters the flow.
    context.push(AzRoutes.storyCamera);
  }

  /// People: requests to answer, friends, and the ways to find somebody.
  void _openPeople() {
    if (_isSearching) {
      setState(() {
        _isSearching = false;
        _searchController.clear();
      });
      ref.read(friendProvider).clearSearch();
    }
    showPeopleSheet(context);
  }

  /// Asks somebody from the search to be friends.
  Future<void> _addFriend(Map<String, dynamic> user) async {
    final id = int.tryParse('${user['id']}');
    if (id == null) return;
    final name = PersonName.of(user) ?? '—';
    final sent = await showAddFriendSheet(
      context,
      userId: id,
      name: name,
      handle: PersonName.handle(user['username']?.toString()),
      avatarUrl: user['profilePictureUrl']?.toString(),
      badge: TeamBadge.parse(user['teamBadge']),
    );
    if (sent) {
      _notices.currentState?.showSnackBar(
        azMessage('Friend request sent to $name', kind: AzMessageKind.done),
      );
    }
  }

  final _searchRegion = Object();
  void _startSearch() {
    if (_isSearching) return;
    HapticFeedback.selectionClick();
    setState(() => _isSearching = true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(workEntriesProvider.select((places) => places.isNotEmpty), (
      _,
      eligible,
    ) {
      if (!eligible && _channel == 1) _selectChannel(0);
    });
    final theme = ref.watch(themeProvider);
    final tone = InboxTone.of(theme);
    final colors = tone.upper;
    final provider = ref.watch(friendProvider);
    // People results cover the chats only once something is typed.
    final showPeople =
        _channel == 0 &&
        _isSearching &&
        _searchController.text.trim().isNotEmpty;
    // The status bar follows the mode, like the upper section under it.
    final overlay = colors.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    final inbox = AzBackLayer(
      active: _isSearching || _showArchived,
      onBack: _isSearching ? _toggleSearch : _toggleArchiveView,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlay.copyWith(statusBarColor: Colors.transparent),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: CustomSingleChildLayout(
            delegate: _layout!,
            child: Stack(
              children: [
                // Behind everything: the upper tone over the top half and the
                // lower tone over the bottom half, so an overscroll at either
                // end shows the tone that belongs there.
                Positioned.fill(
                  child: IgnorePointer(
                    child: Column(
                      children: [
                        Expanded(
                          child: ColoredBox(
                            key: const ValueKey('inbox_upper_tone'),
                            color: tone.upperFill,
                          ),
                        ),
                        Expanded(
                          child: ColoredBox(
                            color: tone.lowerFill,
                            child: const PrintField(child: SizedBox.expand()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Sliding down anywhere here draws the notification
                    // centre, as on Home.
                    NotificationPullDown(
                      child: ColoredBox(
                        color: tone.upperFill,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: ToneTide(
                                upper: tone.upperFill,
                                lower: tone.lowerFill,
                                fromBottom: -11,
                                anchor: true,
                              ),
                            ),
                            // Owner (8 Dec 2026): the chat doodle pack on the
                            // upper tone (white or black), never on the coloured
                            // tone under the conversations.
                            Positioned.fill(
                              child: AzDoodleWallpaper(
                                page: DoodlePage.chat,
                                ink: tone.upper.textPrimary,
                                // Thinned out to nothing above the pills' lower
                                // edge, so the conversations start on a clean tone.
                                fadeBottom: 72,
                              ),
                            ),
                            SafeArea(
                              bottom: false,
                              child: TideArrival(
                                child: _buildHeader(tone, provider),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(
                              key: const ValueKey('inbox_lower_ground'),
                              color: tone.lowerFill,
                            ),
                          ),
                          if (!showPeople) _inboxBlend(tone),
                          Positioned.fill(
                            child: ToneTide(
                              upper: tone.upperFill,
                              lower: tone.lowerFill,
                              fromTop: 11,
                            ),
                          ),
                          Positioned.fill(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Offstage(
                                  offstage: showPeople,
                                  child: TickerMode(
                                    enabled: !showPeople,
                                    child: TideArrival(
                                      lower: true,
                                      child: _buildInbox(tone, provider),
                                    ),
                                  ),
                                ),
                                if (showPeople)
                                  _buildSearchResults(tone, provider),
                              ],
                            ),
                          ),
                          // Rows scrolling up ease into the upper tone instead
                          // of meeting it at a hard edge.
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 14,
                            child: IgnorePointer(
                              child: TideRestingEdge(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        tone.upperFill,
                                        tone.upperFill.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                // Telegram-style stories: while the rail is between its open
                // row and the stack in the title's place, the same avatars fly
                // between the two.
                Positioned.fill(
                  child: StoryMorphOverlay(
                    scroll: _inboxScroll,
                    railScroll: _railHScroll,
                    rowAnchor: _railSlotKey,
                    stackAnchor: _titleSlotKey,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return ScaffoldMessenger(key: _notices, child: inbox);
  }

  /// Title (or the collapsed stories in its place), the search field and the action pills: all on the upper
  /// tone.
  Widget _buildHeader(InboxTone tone, FriendProvider provider) {
    final showWork = ref.watch(
      workEntriesProvider.select((places) => places.isNotEmpty),
    );
    final hasArchive =
        _channel == 0 &&
        _entries(
          provider,
          ref.watch(groupListProvider).valueOrNull ?? const [],
          offline: _offlineRows(provider),
        ).any((e) => e.archived);
    final hideArchive = ref.watch(hideArchiveProvider) != false;
    final colors = tone.upper;
    Widget circle({required IconData icon, double size = 20}) => Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: tone.chipFill, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Icon(icon, color: colors.textPrimary, size: size),
    );

    final title = Padding(
      padding: const EdgeInsets.only(left: 20),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Chats',
            key: const ValueKey('inbox_title'),
            maxLines: 1,
            style: AzText.display.copyWith(
              color: colors.textPrimary,
              fontSize: 30,
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 48,
            child: _buildSearchAndActions(
              tone,
              title: SizedBox(
                key: _titleSlotKey,
                height: StoryRailCompact.height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedBuilder(
                      animation: _inboxScroll,
                      builder: (context, child) {
                        final p = StoryMorphOverlay.progressOf(_inboxScroll);
                        return Opacity(
                          opacity: ((p - 0.5) / 0.5).clamp(0.0, 1.0),
                          child: child,
                        );
                      },
                      child: title,
                    ),
                    StoryRailCompact(
                      onTap: _openRail,
                      railOpen: _railOpenNotifier,
                      reveal: _inboxScroll,
                      inTitle: true,
                    ),
                  ],
                ),
              ),
              people: widget.inShell
                  ? null
                  : Semantics(
                      button: true,
                      label: 'People',
                      child: ScaleTap(
                        onTap: _openPeople,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            circle(icon: HugeIconsStroke.userMultiple),
                            if (provider.pendingRequests.isNotEmpty)
                              Positioned(
                                top: -2,
                                right: -2,
                                child: ChatUnreadBadge(
                                  count: provider.pendingRequests.length,
                                  fontSize: 10,
                                  glow: false,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          // The open story row: the row directly under the collapsed stories
          // (the title's place). It opens here and pushes the search field
          // and everything under it down; it does not travel past them.
          StoryRailSlot(
            key: _railSlotKey,
            listenable: _inboxScroll,
            progress: () => StoryMorphOverlay.progressOf(_inboxScroll),
            extent: StoryRailMetrics.height,
            dragScroll: _inboxScroll,
            child: _buildStoryRow(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
            child: Row(
              children: [
                // The active channel is only as wide as its icon and name;
                // the space left over separates it from the other two.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _showArchived
                        ? TextButton.icon(
                            key: const ValueKey('inbox_archive_back'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: colors.textPrimary,
                            ),
                            onPressed: _toggleArchiveView,
                            icon: const Icon(HugeIconsStroke.arrowLeft01),
                            label: const Text(
                              'Archive',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          )
                        : _channelButton(tone, _channel),
                  ),
                ),
                if (hasArchive && !hideArchive && !_showArchived)
                  IconButton(
                    key: const ValueKey('inbox_archived_row'),
                    tooltip: 'Archive',
                    onPressed: _toggleArchiveView,
                    icon: Icon(
                      HugeIconsSolid.archive02,
                      color: colors.textPrimary,
                      size: 20,
                    ),
                  ),
                for (final index in [0, if (showWork) 1, 2])
                  if (index != _channel)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: _channelButton(tone, index),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The search button and the action pills. Search grows over the pills in
  /// this one row; they stay laid out where they were, so closing it brings
  /// back the same row at the same place.
  Widget _buildSearchAndActions(
    InboxTone tone, {
    required Widget title,
    Widget? people,
  }) {
    final actions = _visibleActions();
    final motion = AzControlMotion.of(context, ref);
    return LayoutBuilder(
      builder: (context, box) {
        final start = (box.maxWidth * .32).clamp(110.0, 140.0);
        final end = people == null ? 6.0 : 52.0;
        return TweenAnimationBuilder<double>(
          tween: Tween(end: _isSearching ? 1.0 : 0.0),
          duration: AzMotion.of(context).travel
              ? motion.selection
              : Duration.zero,
          curve: motion.curve,
          builder: (context, t, _) {
            final left = start + (14 - start) * t;
            final width = 48 + (box.maxWidth - 76) * t;
            return Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: _isSearching,
                    child: ExcludeSemantics(
                      excluding: _isSearching,
                      child: Opacity(
                        opacity: 1 - t,
                        child: Row(
                          children: [
                            SizedBox(
                              width: start,
                              height: 48,
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: title,
                              ),
                            ),
                            const SizedBox(width: 48),
                            Expanded(
                              child: actions.isEmpty
                                  ? const SizedBox.shrink()
                                  : InboxActionPills(
                                      inHeader: true,
                                      tone: tone,
                                      onAction: _onAction,
                                      actions: actions,
                                    ),
                            ),
                            SizedBox(
                              width: end,
                              child: people == null
                                  ? null
                                  : Center(child: people),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: left,
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: TapRegion(
                    groupId: _searchRegion,
                    onTapOutside: (_) {
                      if (_isSearching) _toggleSearch();
                    },
                    child: _isSearching && width >= 150
                        ? _buildSearchField(tone)
                        : IconButton.filled(
                            key: const ValueKey('inbox_search_button'),
                            tooltip: const [
                              'Search chats, messages and people',
                              'Search work chats',
                              'Search marketplace chats',
                            ][_channel],
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xff47c6ff),
                              foregroundColor: const Color(0xff08090c),
                            ),
                            onPressed: _startSearch,
                            icon: const Icon(HugeIconsSolid.search01, size: 21),
                          ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ── Action pills ─────────────────────────────────────────────────────────

  /// The pills that exist right now. Launch edition: Send, Request, Ticket
  /// and Scan all move money, so they vanish together while sending waits, and
  /// Susu vanishes while Susu waits. Group always stays.
  List<InboxAction> _visibleActions() {
    final sendWaits =
        !LaunchEdition.externalRecords &&
        ref.watch(featureLockedProvider(LaunchFeature.send));
    final susuWaits = ref.watch(featureLockedProvider(LaunchFeature.susu));
    return [
      for (final a in InboxAction.values)
        if ((!LaunchEdition.externalRecords ||
                (a != InboxAction.ticket && a != InboxAction.scan)) &&
            !(sendWaits &&
                (a == InboxAction.send ||
                    a == InboxAction.request ||
                    a == InboxAction.ticket ||
                    a == InboxAction.scan)) &&
            !(susuWaits && a == InboxAction.susu))
          a,
    ];
  }

  void _onAction(InboxAction a) {
    if (LaunchEdition.externalRecords &&
        (a == InboxAction.send || a == InboxAction.request)) {
      context.push(
        AzRoutes.send(mode: a == InboxAction.request ? 'request' : null),
      );
      return;
    }
    switch (a) {
      case InboxAction.send:
        _pickFriendThen(ChatStartAction.send);
      case InboxAction.request:
        _pickFriendThen(ChatStartAction.request);
      case InboxAction.ticket:
        _pickFriendThen(ChatStartAction.ticket);
      case InboxAction.scan:
        _pickFriendThen(ChatStartAction.send, scan: true);
      case InboxAction.group:
        pushWithVerticalTransition(context, const GroupCreateScreen());
      case InboxAction.susu:
        context.push(AzRoutes.susuHub);
    }
  }

  /// Asks who it is for (friends, search or a scanned code), then opens
  /// that chat on the action's sheet. Money moves only between friends, so
  /// someone not connected is told so and nothing opens.
  Future<void> _pickFriendThen(
    ChatStartAction action, {
    bool scan = false,
  }) async {
    final picked = await showRecipientSelectorSheet(
      context,
      openScannerOnShow: scan,
    );
    if (picked == null || !mounted) return;
    final friendshipId = picked.friendshipId;
    final name = picked.displayName ?? picked.username ?? 'them';
    if (friendshipId == null || friendshipId.isEmpty) {
      _notices.currentState?.showSnackBar(
        SnackBar(content: Text('Add $name as a friend first to chat and pay.')),
      );
      return;
    }
    final entry = InboxEntry(
      kind: InboxKind.friend,
      id: friendshipId,
      title: name,
      friendId: picked.userId,
    );
    _openEntry(entry, startAction: action);
  }

  // ── Swipe actions ────────────────────────────────────────────────────────

  /// The people or the groups could not be read, so an empty list means
  /// nothing.
  bool get _listFailed =>
      ref.read(friendProvider).friendsFailed ||
      ref.read(groupListProvider).hasError;

  void _readAgain() {
    ref.invalidate(groupListProvider);
    unawaited(ref.read(friendProvider).refreshAll());
  }

  /// Whether the server took the change.
  Future<bool> _setPreference(
    InboxEntry e, {
    bool? muted,
    bool? archived,
  }) async {
    try {
      if (e.kind == InboxKind.group) {
        await ref
            .read(groupListProvider.notifier)
            .setChatPreference(e.id, muted: muted, archived: archived);
      } else {
        await ref
            .read(friendProvider)
            .setChatPreference(e.id, muted: muted, archived: archived);
      }
      return mounted;
    } catch (_) {
      if (!mounted) return false;
      _notices.currentState?.showSnackBar(
        const SnackBar(content: Text("Couldn't save that. Try again.")),
      );
      return false;
    }
  }

  Future<void> _toggleMute(InboxEntry e) async {
    if (!await _setPreference(e, muted: !e.muted) || !mounted) return;
    _notices.currentState?.showSnackBar(
      SnackBar(
        content: Text(e.muted ? '${e.title} unmuted' : '${e.title} muted'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _toggleArchive(InboxEntry e) async {
    final archiving = !e.archived;
    if (!await _setPreference(e, archived: archiving) || !mounted) return;
    _notices.currentState?.showSnackBar(
      SnackBar(
        content: Text(archiving ? 'Chat archived' : 'Chat moved back'),
        persist: false,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _setPreference(e, archived: !archiving),
        ),
      ),
    );
  }

  Widget _row(InboxEntry e, {required bool offline}) {
    if (e.kind == InboxKind.group && e.group?.status == 'OFFLINE') {
      return InboxRow(
        key: ValueKey('inbox_offline_group_${e.id}'),
        entry: e,
        onTap: () => _openEntry(e),
      );
    }
    if (offline && e.kind == InboxKind.friend) {
      // A copy on this phone is enough to revisit a conversation. Only
      // current friendships can expose the swipe actions or start a payment.
      return InboxRow(
        key: ValueKey('inbox_offline_friend_${e.id}'),
        entry: e,
        onTap: () => _openEntry(e),
      );
    }
    return InboxSwipeRow(
      key: ValueKey('inbox_swipe_${e.kind.name}_${e.id}'),
      rowId: '${e.kind.name}:${e.id}',
      openRow: _openRow,
      muted: e.muted,
      archived: e.archived,
      onMute: () => _toggleMute(e),
      onArchive: () => _toggleArchive(e),
      // Launch edition: no swipe-to-send while sending waits.
      onSend:
          e.kind == InboxKind.friend &&
              (LaunchEdition.externalRecords ||
                  !ref.watch(featureLockedProvider(LaunchFeature.send)))
          ? () => _openEntry(e, startAction: ChatStartAction.send)
          : null,
      child: InboxRow(entry: e, onTap: () => _openEntry(e), onLongPress: null),
    );
  }

  Widget _channelButton(InboxTone tone, int index) {
    const labels = ['Personal', 'Work', 'Marketplace'];
    const icons = [
      HugeIconsSolid.userGroup,
      HugeIconsStroke.briefcase01,
      HugeIconsSolid.store01,
    ];
    final selected = index == _channel;
    final label = labels[index];
    final icon = Icon(icons[index], size: 20);
    final counted = switch (index) {
      1 => WorkUnreadLabel(icon),
      2 => Consumer(
        child: icon,
        builder: (context, ref, icon) =>
            withUnread(icon!, ref.watch(businessUnreadProvider).valueOrNull),
      ),
      _ => icon,
    };
    return Semantics(
      selected: selected,
      child: TextButton(
        key: ValueKey('channel-$index'),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.standard,
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.symmetric(horizontal: selected ? 16 : 12),
          backgroundColor: selected ? tone.upper.textPrimary : tone.chipFill,
          foregroundColor: selected
              ? (tone.upper.isDark ? Colors.black : Colors.white)
              : tone.upper.textPrimary,
        ),
        onPressed: () => _selectChannel(index),
        child: selected
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  counted,
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              )
            : Tooltip(message: label, child: counted),
      ),
    );
  }

  Widget _buildSearchField(InboxTone tone) {
    final colors = tone.upper;
    return GestureDetector(
      key: const ValueKey('inbox_search_field'),
      behavior: HitTestBehavior.opaque,
      onTap: _startSearch,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: tone.chipFill,
          borderRadius: BorderRadius.circular(23),
        ),
        padding: const EdgeInsets.only(left: 14, right: 6),
        child: Row(
          children: [
            Icon(HugeIconsSolid.search01, color: colors.textTertiary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _searchController,
                autofocus: true,
                onTap: _startSearch,
                onChanged: (q) {
                  _startSearch();
                  _onSearchChanged(q);
                },
                textInputAction: TextInputAction.search,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  hintText: const [
                    'Search chats, messages, people',
                    'Search work chats',
                    'Search marketplace chats',
                  ][_channel],
                  hintStyle: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
            if (_isSearching)
              Semantics(
                button: true,
                label: 'Close search',
                child: GestureDetector(
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    _toggleSearch();
                  },
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    child: Icon(
                      HugeIconsSolid.cancel01,
                      color: colors.textSecondary,
                      size: 18,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResults(InboxTone tone, FriendProvider provider) {
    return TapRegion(
      groupId: _searchRegion,
      child: InboxSearchResults(
        words: _searchController.text,
        chats: _entries(
          provider,
          ref.watch(groupListProvider).valueOrNull ?? const [],
        ),
        people: provider,
        tone: tone,
        bottom: _bottomClearance(context),
        onChat: (chat, {messageId}) => _openEntry(chat, messageId: messageId),
        onPerson: _openPersonFromSearch,
        onAdd: _addFriend,
        onSearchPeopleAgain: () => provider.searchUsers(_searchController.text),
      ),
    );
  }

  // ── Inbox (Overhaul 04 · UX pass C) ──────────────────────────────────
  // The chat list is the only vertical scroll owner. The story rail is a
  // sliver *before* the center, so it lives at negative offsets — and the
  // hub STARTS at the open detent: the rail is open by default on entry.
  // Scrolling into the message list collapses it into the compact strip
  // (snap physics: deliberate band resistance, casual flicks spring back);
  // returning to the top stops at CLOSED (offset 0) — no automatic reopen.

  // Keep local rows out of people searches, recipients and other channels.
  // A confirmed empty inbox also supersedes what the phone held.
  List<Map<String, dynamic>> _offlineRows(FriendProvider provider) =>
      _channel == 0 && provider.friends.isEmpty && !provider.friendsRead
      ? provider.offlineFriends
      : const [];

  Widget _buildInbox(InboxTone tone, FriendProvider provider) {
    final travel = AzMotion.of(context).travel;
    final groupsAsync = ref.watch(groupListProvider);
    final groups = groupsAsync.valueOrNull ?? const <GroupSummary>[];

    final saved = _channel == 0 && !groupsAsync.hasValue
        ? ref.watch(offlineGroupsProvider).unwrapPrevious().valueOrNull
        : null;
    final offline = _offlineRows(provider);
    final loading =
        provider.isLoading &&
        provider.friends.isEmpty &&
        (saved == null || saved.isEmpty) &&
        offline.isEmpty &&
        (groupsAsync.isLoading || groups.isEmpty);
    final entries = _entries(provider, groups, offline: offline);
    if (saved != null && saved.isNotEmpty) {
      for (final g in saved) {
        entries.add(
          InboxEntry(
            kind: InboxKind.group,
            id: g.thread,
            title: g.name,
            preview: 'Saved on this phone',
            lastAt: g.updatedAt,
            group: GroupSummary(
              id: g.thread,
              name: g.name,
              status: 'OFFLINE',
              members: const [],
              updatedAt: g.updatedAt,
            ),
            archived: g.archived,
            muted: g.muted,
          ),
        );
      }
      entries.sort(InboxEntry.compare);
    }

    return RefreshIndicator(
      // Personal is kept fresh by its providers.
      notificationPredicate: (n) =>
          _channel != 0 && defaultScrollNotificationPredicate(n),
      onRefresh: () async {
        await _contextInboxes[_channel]?.currentState?.refresh();
      },
      child: Listener(
        onPointerDown: (e) {
          _pullStart =
              _channel == 0 &&
                  !_showArchived &&
                  !_isSearching &&
                  entries.any((item) => item.archived) &&
                  _inboxScroll.hasClients &&
                  _inboxScroll.offset <=
                      _inboxScroll.position.minScrollExtent + 1
              ? e.position
              : null;
        },
        onPointerMove: (e) {
          final start = _pullStart;
          if (start == null) return;
          final delta = e.position - start;
          if (delta.dx.abs() > 20 && delta.dx.abs() > delta.dy) {
            _pullStart = null;
            _pullDistance.value = 0;
          } else {
            _pullDistance.value = (delta.dy / 96).clamp(0, 1);
          }
        },
        onPointerCancel: (_) {
          _pullStart = null;
          _pullDistance.value = 0;
        },
        onPointerUp: (_) {
          final reveal = _pullStart != null && _pullDistance.value >= 1;
          _pullStart = null;
          _pullDistance.value = 0;
          if (reveal) {
            HapticFeedback.selectionClick();
            _toggleArchiveView();
          }
        },
        child: ValueListenableBuilder<double>(
          valueListenable: _pullDistance,
          child: InboxRailViewport(
            controller: _inboxScroll,
            child: _buildInboxScroll(
              tone,
              entries,
              travel,
              loading,
              offline: offline.isNotEmpty,
            ),
          ),
          builder: (context, p, child) => Stack(
            fit: StackFit.expand,
            children: [
              if (p > 0)
                Align(
                  alignment: Alignment.topCenter,
                  child: Opacity(
                    opacity: p,
                    child: Text(
                      p >= 1 ? 'Release for Archive' : 'Archive',
                      style: TextStyle(color: tone.lower.textPrimary),
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(
                  0,
                  travel ? 36 * Curves.easeOut.transform(p) : 0,
                ),
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Paint the first sliver's gradient behind the waves. The viewport already
  // offsets the story rail, so only overscroll and positive list travel move it.
  Widget _inboxBlend(InboxTone tone) {
    return Positioned(
      key: const ValueKey('inbox-blend-background'),
      top: 0,
      left: 0,
      right: 0,
      child: AnimatedBuilder(
        animation: _inboxScroll,
        child: SizedBox(
          height: 22,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tone.upperFill, tone.lowerFill],
              ),
            ),
          ),
        ),
        builder: (context, blend) {
          var gap = 0.0;
          var travel = 0.0;
          if (_inboxScroll.hasClients) {
            final pos = _inboxScroll.position;
            if (pos.hasContentDimensions && pos.hasPixels) {
              gap = (pos.minScrollExtent - pos.pixels).clamp(0.0, 400.0);
              travel = pos.pixels.clamp(0.0, 22.0);
            }
          }
          return ClipRect(
            child: Transform.translate(
              offset: Offset(0, -travel),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: gap,
                    child: ColoredBox(color: tone.upperFill),
                  ),
                  blend!,
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// The open story row, shown in the header's story slot.
  Widget _buildStoryRow() {
    return StoryRailStrip(
      onOpenGroup: (groups, i) =>
          StoryViewerScreen.open(context, groups: groups, initialGroupIndex: i),
      onCreate: _pickAndCreateStory,
      controller: _railHScroll,
      // The story hold dial's left (profile) and right (message):
      // reachable when the author is someone you have a chat with.
      personActions: StoryPersonActions(
        canReach: (g) => _friendEntryFor(g.authorId) != null,
        openProfile: (g) {
          final e = _friendEntryFor(g.authorId);
          if (e == null) return;
          pushWithVerticalTransition(
            context,
            ChatProfileScreen(
              friendshipId: e.id,
              fallbackUsername: e.title,
              // From a story there is no chat underneath: Message
              // replaces the profile with the conversation.
              onMessage: () {
                Navigator.of(context).pop();
                _openEntry(e);
              },
            ),
          );
        },
        message: (g) {
          final e = _friendEntryFor(g.authorId);
          if (e != null) _openEntry(e);
        },
      ),
    );
  }

  Widget _buildInboxScroll(
    InboxTone tone,
    List<InboxEntry> entries,
    bool travel,
    bool loading, {
    required bool offline,
  }) {
    final active = [
      for (final e in entries)
        if (e.archived == _showArchived) e,
    ];
    return CustomScrollView(
      key: const ValueKey('inbox_scroll'),
      controller: _inboxScroll,
      center: _centerKey,
      physics: StoryRailSnapPhysics(
        progressive: true,
        travel: travel,
        parent: const AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        // Before center → negative offsets → the OPEN detent sits at
        // minScrollExtent, where the controller starts (UX pass C). The
        // story row belongs to the upper tone.
        // The row itself lives in the header (see [_buildStoryRow]); this
        // keeps its extent in the scroll range.
        const InboxStoryRailSliver(),
        // Center → offset 0 at the top of the viewport.
        SliverMainAxisGroup(
          key: _centerKey,
          slivers: [
            // The collapsed stories live in the title's place (header),
            // so nothing of the rail sits between it and the list.
            // The moving gradient is painted behind the rows by _inboxBlend.
            const SliverToBoxAdapter(
              child: SizedBox(key: ValueKey('inbox_tone_blend'), height: 22),
            ),
            // The lower tone itself is painted behind the scroll view (with
            // the doodles); the rows sit straight on it.
            SliverMainAxisGroup(
              key: const ValueKey('inbox_lower_tone'),
              slivers: [
                // Only the rows change with the channel; the rail and the
                // scroll position under the header are shared.
                if (_channel != 0)
                  _contextRows(tone)
                else if (loading)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        // The Rive loader; the original spinner stays as its
                        // fallback.
                        child: AzRiveLoader(
                          accent: tone.unreadInk,
                          fallback: CircularProgressIndicator(
                            color: tone.unreadInk,
                            strokeWidth: 2,
                          ),
                        ),
                      ),
                    ),
                  )
                else ...[
                  if (_showArchived && active.isEmpty)
                    const SliverToBoxAdapter(
                      child: Center(child: Text('No archived chats')),
                    )
                  else if (active.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      // The centred sliver also counts the rail before its
                      // origin. Keep the action inside the visible space above
                      // the navigation band, even before the first scroll.
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom:
                              StoryRailMetrics.height +
                              _bottomClearance(context),
                        ),
                        child: _listFailed
                            ? LoadFailedState(
                                title: 'Your chats could not be read',
                                message:
                                    'They are safe. Check your internet, then '
                                    'try again.',
                                onRetry: _readAgain,
                              )
                            : _emptyInbox(tone.lower),
                      ),
                    )
                  else
                    // No dividers: even spacing carries the rhythm.
                    SliverList.builder(
                      itemCount: active.length,
                      itemBuilder: (context, i) =>
                          _row(active[i], offline: offline),
                    ),
                ],
                // Live band clearance — the shell publishes the exact
                // height (lib/theme/nav_band_clearance.dart), so the last
                // inbox row clears the pill on every device.
                SliverPadding(
                  key: const ValueKey('inbox_nav_clearance_sliver'),
                  padding: EdgeInsets.only(bottom: _bottomClearance(context)),
                ),
                // A short list still ends on the lower tone.
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: SizedBox.shrink(),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  /// The Work or Marketplace rows, in the lower tone's inks.
  Widget _contextRows(InboxTone tone) {
    final text = Theme.of(context).textTheme;
    return DefaultTextStyle.merge(
      style: TextStyle(color: tone.lower.textPrimary),
      child: ListTileTheme(
        data: ListTileThemeData(
          textColor: tone.lower.textPrimary,
          titleTextStyle: text.titleMedium?.copyWith(
            color: tone.lower.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
          subtitleTextStyle: text.bodyMedium?.copyWith(
            color: tone.lower.textSecondary,
            fontSize: 14,
          ),
        ),
        child: ContextInbox(
          key: _contextInboxes[_channel],
          work: _channel == 1,
          query: _isSearching ? _searchController.text : '',
          searchRegion: _searchRegion,
        ),
      ),
    );
  }

  /// Friends (typed via [InboxEntry.fromFriend]) and groups in one list,
  /// pinned first then most-recent activity — the same ordering the old
  /// `_ChatListEntry` produced.
  List<InboxEntry> _entries(
    FriendProvider provider,
    List<GroupSummary> groups, {
    List<Map<String, dynamic>> offline = const [],
  }) {
    final member = ref.read(authProvider).user;
    final currentUsername = member?.username ?? '';
    final currentId = int.tryParse(member?.id ?? '');
    final list = <InboxEntry>[
      for (final f in offline.isEmpty ? provider.friends : offline)
        InboxEntry.fromFriend(f, currentUsername: currentUsername),
      for (final g in groups)
        InboxEntry.fromGroup(
          g,
          currentUsername: currentUsername,
          currentUserId: currentId,
        ),
    ]..sort(InboxEntry.compare);
    return list;
  }

  /// A people-search result opens a profile: the full one (with Send and
  /// Message) for a friend, the public one (with Add friend) for anyone
  /// else. Rows used to do nothing on tap.
  void _openPersonFromSearch(
    Map<String, dynamic> user,
    SearchFriendship status,
  ) {
    HapticFeedback.selectionClick();
    final rawId = user['id'];
    final id = rawId is int ? rawId : int.tryParse('$rawId');
    if (id == null) return;
    final username = PersonName.of(user) ?? '';
    if (status == SearchFriendship.friends) {
      final e = _friendEntryFor(id);
      if (e != null) {
        pushWithVerticalTransition(
          context,
          ChatProfileScreen(
            friendshipId: e.id,
            fallbackUsername: e.title,
            onMessage: () {
              Navigator.of(context).pop();
              _openEntry(e);
            },
          ),
        );
        return;
      }
    }
    if (status == SearchFriendship.unavailable) return;
    pushWithVerticalTransition(
      context,
      PersonProfileScreen(userId: id, username: username),
    );
  }

  /// The conversation entry for a user id (a story author), if the user
  /// has one with them.
  InboxEntry? _friendEntryFor(int userId) {
    for (final f in ref.read(friendProvider).friends) {
      final e = InboxEntry.fromFriend(f);
      if (e.friendId == userId) return e;
    }
    return null;
  }

  void _openEntry(
    InboxEntry e, {
    ChatStartAction? startAction,
    String? messageId,
  }) {
    HapticFeedback.selectionClick();
    _openRow.value = null;
    if (e.kind == InboxKind.group) {
      pushWithVerticalTransition(
        context,
        GroupChatScreen(groupId: e.id, messageId: messageId),
      );
      return;
    }
    pushWithVerticalTransition(
      context,
      FriendChatScreen(
        friendshipId: e.id,
        friendUsername: e.title,
        friendId: e.friendId ?? 0,
        startAction: startAction,
        messageId: messageId,
      ),
    ).then((_) {
      if (!mounted) return;
      ref.read(friendProvider).fetchFriends();
      ref.read(friendProvider).fetchUnreadCount();
    });
  }

  Widget _emptyInbox(AzamanColors colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PremiumGlassContainer(
                  blur: 20,
                  opacity: 0.05,
                  borderRadius: 60,
                  padding: const EdgeInsets.all(28),
                  child: Icon(
                    HugeIconsStroke.userGroup,
                    color: colors.accent,
                    size: 56,
                  ),
                )
                .animate(onPlay: (c) => c.loopInMotion(context, reverse: true))
                .scale(
                  begin: const Offset(1, 1),
                  end: const Offset(1.05, 1.05),
                  duration: 2000.ms,
                  curve: Curves.easeInOut,
                ),
            const SizedBox(height: 28),
            Text(
              'Your inbox is empty',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 20,
                letterSpacing: -0.4,
              ),
            ).animate().fadeIn(delay: 200.ms, duration: 400.ms),
            const SizedBox(height: 10),
            Text(
              'Add friends by their Azaman ID to start chatting.',
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
            ).animate().fadeIn(delay: 300.ms, duration: 400.ms),
            const SizedBox(height: 24),
            GestureDetector(
                  onTap: () => pushWithVerticalTransition(
                    context,
                    const ContactsScreen(),
                  ),
                  child: Container(
                    key: const ValueKey('inbox-find-friends'),
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 15,
                    ),
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(
                      'Find Friends',
                      style: TextStyle(
                        color: colors.isDark ? Colors.black : Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
                .animate()
                .fadeIn(delay: 400.ms, duration: 400.ms)
                .slideY(begin: 0.1, end: 0),
          ],
        ),
      ),
    );
  }
}

/// Keeps the page at its full height while the keyboard shortens the body, so
/// opening search moves neither the header nor the rail: the keyboard covers
/// the lower rows, which scroll clear of it.
class _KeyboardProofLayout extends SingleChildLayoutDelegate {
  _KeyboardProofLayout(this.view);

  final FlutterView view;
  double? _rest;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final body = constraints.maxHeight;
    if (keyboard <= 0) _rest = body;
    return BoxConstraints.tightFor(
      width: constraints.maxWidth,
      height: (_rest ?? body + keyboard).clamp(body, body + keyboard),
    );
  }

  @override
  bool shouldRelayout(_KeyboardProofLayout oldDelegate) =>
      view != oldDelegate.view;
}
