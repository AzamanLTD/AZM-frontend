import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FlutterView;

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
import 'package:azaman/widgets/rive/az_rive_loaders.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:azaman/widgets/premium_glass_container.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_swipe_row.dart';
import 'package:azaman/widgets/send/recipient_selector_sheet.dart';
import 'package:azaman/screens/group_chat/group_create_screen.dart';
import 'package:azaman/widgets/inbox/search_friendship.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/widgets/inbox/inbox_row.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'context_inbox.dart';
import 'package:azaman/work/team_chat.dart' show WorkUnreadLabel;
import 'package:azaman/widgets/stories/inbox_story_rail_sliver.dart';
import 'package:azaman/widgets/stories/story_morph_overlay.dart';
import 'package:azaman/widgets/stories/story_rail_compact.dart';
import 'package:azaman/widgets/stories/story_rail_slot.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart'
    show StoryRailMetrics, StoryRailStrip, StoryPersonActions;
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/stories/story_rail_snap_physics.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/widgets/az_icon_tap.dart';

class FriendsHubScreen extends ConsumerStatefulWidget {
  const FriendsHubScreen({super.key, this.showRequests = false});

  /// Opens the friend requests once the screen shows (a friend-request
  /// notification lands here).
  final bool showRequests;

  @override
  ConsumerState<FriendsHubScreen> createState() => _FriendsHubScreenState();
}

class _FriendsHubScreenState extends ConsumerState<FriendsHubScreen>
    with WidgetsBindingObserver {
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

  /// Archived chats show under their own row at the top of the list.
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inboxScroll.addListener(_onInboxScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(friendProvider).refreshAll();
      if (widget.showRequests) _openRequestsSheet();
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
    setState(() => _channel = index);
  }

  Future<void> _pickAndCreateStory() async {
    // NEW-A: the whole camera → editor → creation chain now lives in the
    // router (/story-camera owns it); this screen just enters the flow.
    context.push(AzRoutes.storyCamera);
  }

  Future<void> _openRequestsSheet() async {
    HapticFeedback.selectionClick();
    if (_isSearching) {
      setState(() {
        _isSearching = false;
        _searchController.clear();
      });
      ref.read(friendProvider).clearSearch();
    }

    await ref.read(friendProvider).fetchPendingRequests();
    if (!mounted) return;

    final colors = ref.read(themeProvider).colors;

    // NEW-B: Panel weight. The request list is unbounded — a user can have any
    // number of pending requests — and the old code faked a maxHeight of 0.72
    // rather than using a detent. The Panel supplies that, and the list scrolls
    // through the sheet's own controller.
    await AzamanSheet.showPanel<void>(
      context,
      builder: (sheetContext, scrollController) {
        return Consumer(
          builder: (context, ref, _) {
            final provider = ref.watch(friendProvider);
            final bottomInset = MediaQuery.of(sheetContext).padding.bottom;
            // NEW-B: the weight owns surface, radius, safe-area and the
            // handle, so the old Container + handle bar are deleted.
            return Padding(
              padding: EdgeInsets.fromLTRB(18, 8, 18, bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Requests',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (provider.pendingRequests.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.softSurface,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${provider.pendingRequests.length}',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      const Spacer(),
                      AzIconTap(
                        label: 'Close',
                        onTap: () => Navigator.pop(sheetContext),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: colors.softSurface,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            HugeIconsSolid.cancel01,
                            color: colors.textPrimary,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: _buildRequestsSheetBody(
                      colors,
                      provider,
                      scrollController,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showAddFriendDialog(Map<String, dynamic> user) {
    final colors = ref.read(themeProvider).colors;
    final messageController = TextEditingController();

    // NEW-B: Panel weight. A keyboard-bound form with a free-text message —
    // unbounded height, and a Send commit that must survive the keyboard
    // opening. The weight owns surface, radius, safe-area and the handle.
    AzamanSheet.showPanel<void>(
      context,
      builder: (ctx, scrollController) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colors.softSurface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    (user['username'] ?? '?')[0].toUpperCase(),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                NameWithTeamBadge(
                  badge: TeamBadge.parse(user['teamBadge']),
                  ink: colors.textPrimary,
                  paper: colors.surface,
                  name: Text(
                    user['username'] ?? 'Unknown',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'ID: ${user['id']}',
                  style: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  decoration: BoxDecoration(
                    color: colors.softSurface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: TextField(
                    controller: messageController,
                    maxLength: 200,
                    maxLines: 3,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Say something... (optional)',
                      hintStyle: TextStyle(
                        color: colors.textTertiary,
                        fontWeight: FontWeight.w500,
                      ),
                      contentPadding: const EdgeInsets.all(14),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      counterStyle: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: GestureDetector(
                    onTap: () async {
                      final success = await ref
                          .read(friendProvider)
                          .sendRequest(
                            user['id'],
                            messageController.text.trim(),
                          );
                      if (!ctx.mounted || !mounted) return;
                      Navigator.pop(ctx);
                      if (success) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Friend request sent to ${user['username']}!',
                            ),
                          ),
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ref.read(friendProvider).error ??
                                  'The friend request could not be sent.',
                            ),
                          ),
                        );
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: colors.accent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'Send Friend Request',
                        style: TextStyle(
                          color: colors.isDark ? Colors.black : Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      messageController.dispose();
    });
  }

  final _searchRegion = Object();
  void _startSearch() {
    if (_isSearching) return;
    HapticFeedback.selectionClick();
    setState(() => _isSearching = true);
  }

  @override
  Widget build(BuildContext context) {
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

    return AzBackLayer(
      active: _isSearching,
      onBack: _toggleSearch,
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
                    ColoredBox(
                      color: tone.upperFill,
                      child: Stack(
                        children: [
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
                            child: _buildHeader(tone, provider),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Offstage(
                                  offstage: showPeople,
                                  child: TickerMode(
                                    enabled: !showPeople,
                                    child: _buildInbox(tone, provider),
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
  }

  /// Title (or the collapsed stories in its place), the two header
  /// actions, the search field and the action pills: all on the upper
  /// tone.
  Widget _buildHeader(InboxTone tone, FriendProvider provider) {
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
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: Row(
              children: [
                // Like the marketplace: when the story rail collapses, its
                // stack takes the title's place; tap it to open the rail.
                Expanded(
                  child: SizedBox(
                    key: _titleSlotKey,
                    height: StoryRailCompact.height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedBuilder(
                          animation: _inboxScroll,
                          builder: (context, child) {
                            final p = StoryMorphOverlay.progressOf(
                              _inboxScroll,
                            );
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
                ),
                Semantics(
                  button: true,
                  label: 'Contacts',
                  child: ScaleTap(
                    onTap: () => pushWithVerticalTransition(
                      context,
                      const ContactsScreen(),
                    ),
                    child: circle(icon: HugeIconsStroke.contactBook, size: 18),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Friend requests',
                  child: ScaleTap(
                    onTap: _openRequestsSheet,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        circle(icon: HugeIconsStroke.userAdd01),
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
              ],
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
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: SizedBox(height: 48, child: _buildSearchAndActions(tone)),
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
                    child: _channelButton(tone, _channel),
                  ),
                ),
                for (final index in [0, 1, 2])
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
  Widget _buildSearchAndActions(InboxTone tone) {
    final actions = _visibleActions();
    return LayoutBuilder(
      builder: (context, box) => TweenAnimationBuilder<double>(
        tween: Tween(end: _isSearching ? 1.0 : 0.0),
        duration: AzMotion.duration(context, const Duration(milliseconds: 220)),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) {
          final width = 48 + (box.maxWidth - 68) * t;
          final pillsWidth = box.maxWidth - 48;
          return Stack(
            children: [
              if (actions.isNotEmpty)
                Positioned(
                  left: width,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: _isSearching,
                    child: ExcludeSemantics(
                      excluding: _isSearching,
                      child: Opacity(
                        opacity: 1 - t,
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.centerRight,
                            minWidth: pillsWidth,
                            maxWidth: pillsWidth,
                            child: InboxActionPills(
                              tone: tone,
                              onAction: _onAction,
                              actions: actions,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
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
                            'Search people',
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
      ),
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
    final name = picked.username ?? picked.displayName ?? 'them';
    if (friendshipId == null || friendshipId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Add $name as a friend first to chat and pay.')),
      );
      return;
    }
    final entry = InboxEntry(
      kind: InboxKind.friend,
      id: friendshipId,
      title: picked.username ?? name,
      friendId: picked.userId,
    );
    _openEntry(entry, startAction: action);
  }

  // ── Swipe actions ────────────────────────────────────────────────────────

  Future<void> _setPreference(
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
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't save that. Try again.")),
      );
    }
  }

  void _toggleMute(InboxEntry e) {
    _setPreference(e, muted: !e.muted);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(e.muted ? '${e.title} unmuted' : '${e.title} muted'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _toggleArchive(InboxEntry e) {
    final archiving = !e.archived;
    _setPreference(e, archived: archiving);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(archiving ? 'Chat archived' : 'Chat moved back'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _setPreference(e, archived: !archiving),
        ),
      ),
    );
  }

  Widget _row(InboxEntry e) {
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

  Widget _archivedRow(InboxTone tone, int count) {
    final colors = tone.lower;
    return Semantics(
      button: true,
      label: _showArchived
          ? 'Archived, $count. Tap to hide'
          : 'Archived, $count. Tap to show',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('inbox_archived_row'),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _showArchived = !_showArchived);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AzSpace.lg + 4,
            vertical: 12,
          ),
          child: Row(
            children: [
              SizedBox(
                width: InboxRow.avatarSize,
                child: Icon(
                  HugeIconsSolid.archive02,
                  size: 22,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Archived',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '$count',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: _showArchived ? 0.5 : 0,
                duration: MotionTokens.standard,
                child: Icon(
                  HugeIconsStroke.arrowDown01,
                  size: 20,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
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
                  if (index == 1) WorkUnreadLabel(icon) else icon,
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
            : Tooltip(
                message: label,
                child: index == 1 ? WorkUnreadLabel(icon) : icon,
              ),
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
                    'Search by username or ID',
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
    return ColoredBox(
      color: tone.lowerFill,
      child: _searchResultsBody(tone, provider),
    );
  }

  /// Results messages sit near the top, where the keyboard leaves room.
  Widget _belowHeader({required Widget child}) => Align(
    alignment: Alignment.topCenter,
    child: Padding(padding: const EdgeInsets.only(top: 28), child: child),
  );

  Widget _searchResultsBody(InboxTone tone, FriendProvider provider) {
    final colors = tone.lower;
    if (provider.isSearchingUsers) {
      return _belowHeader(
        child: CircularProgressIndicator(color: colors.accent, strokeWidth: 2),
      );
    }

    if (provider.searchError != null) {
      return _belowHeader(
        child: Text(
          provider.searchError!,
          style: TextStyle(color: colors.textPrimary),
        ),
      );
    }
    if (_searchController.text.trim().length < 2) {
      return _belowHeader(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HugeIconsSolid.userSearch01,
              size: 44,
              color: colors.textTertiary,
            ),
            const SizedBox(height: 14),
            Text(
              'Search by username or ID',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Type at least 2 characters',
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (provider.searchResults.isEmpty) {
      return _belowHeader(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(HugeIconsSolid.search01, size: 44, color: colors.textTertiary),
            const SizedBox(height: 14),
            Text(
              'No users found',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      key: const ValueKey('friends_search_results_list'),
      // Live band clearance (see lib/theme/nav_band_clearance.dart) plus
      // breathing room — replaces the previous hardcoded 120.
      padding: EdgeInsets.fromLTRB(20, 8, 20, _bottomClearance(context)),
      itemCount: provider.searchResults.length,
      itemBuilder: (context, index) {
        final user = provider.searchResults[index];
        final status = searchFriendshipState(user);
        final requestSent = status == SearchFriendship.requestSent;
        final isFriend = status == SearchFriendship.friends;

        return TapRegion(
          groupId: _searchRegion,
          child: InkWell(
            key: ValueKey('search-person-${user['id']}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openPersonFromSearch(user, status),
            child: Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  ChatAvatar(
                    imageUrl: user['profilePictureUrl']?.toString(),
                    name: (user['username'] ?? '?').toString(),
                    size: 48,
                    cornerRadius: 14,
                    fallbackFill: tone.muted,
                    fallbackInk: tone.mutedInk,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameWithTeamBadge(
                          badge: TeamBadge.parse(user['teamBadge']),
                          ink: colors.textPrimary,
                          paper: tone.lowerFill,
                          name: Text(
                            user['username'] ?? 'Unknown',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          // The handle, never the raw numeric database id.
                          '@${user['username'] ?? ''}',
                          style: TextStyle(
                            color: tone.secondaryInk,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isFriend)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.success.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Friends',
                        style: TextStyle(
                          color: colors.success,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else if (status == SearchFriendship.requestedYou)
                    Container(
                      key: const ValueKey('search-requested-you'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Requested you',
                        style: TextStyle(
                          color: colors.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else if (requestSent)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.softSurface,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Sent',
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else
                    GestureDetector(
                      onTap: () => _showAddFriendDialog(user),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.accent,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'Add',
                          style: TextStyle(
                            color: colors.isDark ? Colors.black : Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Inbox (Overhaul 04 · UX pass C) ──────────────────────────────────
  // The chat list is the only vertical scroll owner. The story rail is a
  // sliver *before* the center, so it lives at negative offsets — and the
  // hub STARTS at the open detent: the rail is open by default on entry.
  // Scrolling into the message list collapses it into the compact strip
  // (snap physics: deliberate band resistance, casual flicks spring back);
  // returning to the top stops at CLOSED (offset 0) — no automatic reopen.

  Widget _buildInbox(InboxTone tone, FriendProvider provider) {
    final travel = AzMotion.of(context).travel;
    final groupsAsync = ref.watch(groupListProvider);
    final groups = groupsAsync.valueOrNull ?? const <GroupSummary>[];

    final loading =
        provider.isLoading &&
        provider.friends.isEmpty &&
        (groupsAsync.isLoading || groups.isEmpty);
    final entries = _entries(provider, groups);

    // The list's ground sits behind the scroll view, so the doodles stay
    // put while the rows move over them (the morph layer that flies the
    // story avatars is mounted over the whole screen, in build).
    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(
            key: const ValueKey('inbox_lower_ground'),
            color: tone.lowerFill,
          ),
        ),
        // Pulled past the open rail, the gap above it stays the upper
        // tone, as before.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AnimatedBuilder(
            animation: _inboxScroll,
            builder: (context, _) {
              var gap = 0.0;
              if (_inboxScroll.hasClients) {
                final pos = _inboxScroll.position;
                if (pos.hasContentDimensions && pos.hasPixels) {
                  gap = (pos.minScrollExtent - pos.pixels).clamp(0.0, 400.0);
                }
              }
              return SizedBox(
                height: gap,
                child: ColoredBox(color: tone.upperFill),
              );
            },
          ),
        ),
        Positioned.fill(
          child: RefreshIndicator(
            // Personal is kept fresh by its providers.
            notificationPredicate: (n) =>
                _channel != 0 && defaultScrollNotificationPredicate(n),
            onRefresh: () async {
              await _contextInboxes[_channel]?.currentState?.refresh();
            },
            child: InboxRailViewport(
              controller: _inboxScroll,
              child: _buildInboxScroll(tone, entries, travel, loading),
            ),
          ),
        ),
      ],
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
    bool loading,
  ) {
    final active = [
      for (final e in entries)
        if (!e.archived) e,
    ];
    final archived = [
      for (final e in entries)
        if (e.archived) e,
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
            // The two tones meet softly, as they do on Home.
            SliverToBoxAdapter(
              child: SizedBox(
                key: const ValueKey('inbox_tone_blend'),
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
                  if (archived.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _archivedRow(tone, archived.length),
                    ),
                  if (archived.isNotEmpty && _showArchived)
                    SliverList.builder(
                      itemCount: archived.length,
                      itemBuilder: (context, i) => _row(archived[i]),
                    ),
                  if (active.isEmpty && archived.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _emptyInbox(tone.lower),
                    )
                  else
                    // No dividers: even spacing carries the rhythm.
                    SliverList.builder(
                      itemCount: active.length,
                      itemBuilder: (context, i) => _row(active[i]),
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
    List<GroupSummary> groups,
  ) {
    final currentUsername = ref.read(authProvider).user?.username ?? '';
    final list = <InboxEntry>[
      for (final f in provider.friends)
        InboxEntry.fromFriend(f, currentUsername: currentUsername),
      for (final g in groups)
        InboxEntry.fromGroup(g, currentUsername: currentUsername),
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
    final username = (user['username'] ?? '').toString();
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
      PersonProfileScreen(
        userId: id,
        username: username,
        requestSent: status == SearchFriendship.requestSent,
        onAddFriend: () {
          Navigator.of(context).pop();
          _showAddFriendDialog(user);
        },
      ),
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

  void _openEntry(InboxEntry e, {ChatStartAction? startAction}) {
    HapticFeedback.selectionClick();
    _openRow.value = null;
    if (e.kind == InboxKind.group) {
      pushWithVerticalTransition(context, GroupChatScreen(groupId: e.id));
      return;
    }
    pushWithVerticalTransition(
      context,
      FriendChatScreen(
        friendshipId: e.id,
        friendUsername: e.title,
        friendId: e.friendId ?? 0,
        startAction: startAction,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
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

  Widget _buildRequestsSheetBody(
    AzamanColors colors,
    FriendProvider provider,
    ScrollController scrollController,
  ) {
    if (provider.isLoading && provider.pendingRequests.isEmpty) {
      return Center(
        child: CircularProgressIndicator(color: colors.accent, strokeWidth: 2),
      );
    }

    if (provider.pendingRequests.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HugeIconsStroke.userGroup,
              size: 44,
              color: colors.textTertiary,
            ),
            const SizedBox(height: 14),
            Text(
              'No requests',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    return AzPullToRefresh(
      onRefresh: () => ref.read(friendProvider).fetchPendingRequests(),
      color: colors.accent,
      backgroundColor: colors.card,
      child: ListView.separated(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 28),
        itemCount: provider.pendingRequests.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final request = provider.pendingRequests[index];
          return _buildRequestSheetTile(request, colors);
        },
      ),
    );
  }

  Widget _buildRequestSheetTile(
    Map<String, dynamic> request,
    AzamanColors colors,
  ) {
    final requester = request['requester'] ?? request['sender'] ?? {};
    final username = requester['username'] ?? request['username'] ?? 'Unknown';
    final message = request['message'] ?? '';
    final id = request['id']?.toString() ?? '';
    final time = _formatRelativeTime(
      request['createdAt'] ?? request['updatedAt'] ?? request['sentAt'],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(15),
                ),
                alignment: Alignment.center,
                child: Text(
                  username.isNotEmpty ? username[0].toUpperCase() : '?',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NameWithTeamBadge(
                      badge: TeamBadge.parse(requester['teamBadge']),
                      ink: colors.textPrimary,
                      paper: colors.softSurface,
                      name: Text(
                        username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      message.toString().trim().isNotEmpty
                          ? message.toString().trim()
                          : 'Wants to connect',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (time.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    time,
                    style: TextStyle(
                      color: colors.textTertiary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () async {
                    HapticFeedback.selectionClick();
                    await ref.read(friendProvider).acceptRequest(id);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Accept',
                      style: TextStyle(
                        color: colors.isDark ? Colors.black : Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () async {
                    HapticFeedback.selectionClick();
                    await ref.read(friendProvider).rejectRequest(id);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colors.divider, width: 1),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Decline',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatRelativeTime(dynamic timestamp) {
    if (timestamp == null) return '';
    final dt = timestamp is DateTime
        ? timestamp
        : DateTime.tryParse(timestamp.toString());
    return InboxEntry.relativeTime(dt);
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
