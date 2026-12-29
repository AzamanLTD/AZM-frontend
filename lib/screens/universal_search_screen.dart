// =============================================================================
// AZAMAN — Universal Search Overlay
//
// One search for the places you can go and the money you have moved. It is a
// page on the two tones: the field sits on the upper tone, results and the
// jump-to list on the lower tone. It looks through what the phone already has:
// chats by name, every setting, the pages, and the transactions loaded in
// Activity when the money lock is open. Shops and dishes are searched on
// their own page, one tap away with the same words.
//
// Reference: Revolut and Cash App search (one field, grouped results, recent
// money first), Linear (command palette).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/currency_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/activity/transaction_receipt_screen.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_search_results.dart' show chatsNamed;
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/widgets/nav_transitions.dart';

// ── Search result model ──────────────────────────────────────────────────────

enum SearchCategory {
  chats('Chats', HugeIconsSolid.message01),
  activity('Activity', HugeIconsSolid.note01),
  pages('Pages', HugeIconsSolid.dashboardSquare01),
  settings('Settings', HugeIconsSolid.settings01);

  final String label;
  final IconData icon;
  const SearchCategory(this.label, this.icon);
}

// ── Quick actions (always available) ────────────────────────────────────────

class _QuickAction {
  final String title;
  final String subtitle;
  final IconData icon;

  /// A registered route, or null when the page has no route and is opened
  /// directly ([screen]).
  final String? route;
  final Widget Function()? screen;
  final List<String> keywords;

  _QuickAction({
    required this.title,
    required this.icon,
    this.route,
    this.screen,
    this.keywords = const [],
  }) : subtitle = '',
       assert(route != null || screen != null);
}

/// Close search, then open the action. Popping first keeps the pop from
/// landing on the page that was just opened.
void _openQuickAction(BuildContext context, _QuickAction action) {
  AzamanHaptics.nav();
  final router = GoRouter.of(context);
  final navigator = Navigator.of(context);
  final screen = action.screen;
  navigator.pop();
  if (action.route != null) {
    router.push(action.route!);
  } else if (screen != null) {
    pushWithVerticalTransition(navigator.context, screen());
  }
}

final _quickActions = <_QuickAction>[
  _QuickAction(
    title: 'Send Money',
    icon: HugeIconsSolid.moneySend01,
    route: AzRoutes.send(),
    keywords: ['send', 'transfer', 'pay'],
  ),
  _QuickAction(
    title: 'Marketplace',
    icon: HugeIconsSolid.store01,
    route: AzRoutes.businessMarketHome,
    keywords: ['market', 'shop', 'business', 'store', 'buy', 'sell'],
  ),
  _QuickAction(
    title: 'Susu Groups',
    icon: HugeIconsSolid.group01,
    route: '/susu',
    keywords: ['susu', 'savings', 'group', 'rosca'],
  ),
  _QuickAction(
    title: 'Vaults',
    icon: HugeIconsSolid.safeBox,
    route: '/savings',
    keywords: ['vault', 'savings', 'goal', 'save'],
  ),
  _QuickAction(
    title: 'Chat',
    icon: HugeIconsSolid.message01,
    route: '/messages',
    keywords: ['chat', 'message', 'talk', 'dm'],
  ),
  _QuickAction(
    title: 'Notifications',
    icon: HugeIconsSolid.notification01,
    route: '/notifications',
    keywords: ['notification', 'alert', 'bell'],
  ),
  _QuickAction(
    title: 'Profile',
    icon: HugeIconsSolid.userCircle,
    screen: () => const ProfileScreen(),
    keywords: ['profile', 'account'],
  ),
  _QuickAction(
    title: 'Invite friends',
    icon: HugeIconsSolid.gift,
    route: '/referral',
    keywords: ['refer', 'invite', 'friend', 'reward'],
  ),
  _QuickAction(
    title: 'QR Scanner',
    icon: HugeIconsSolid.qrCode01,
    screen: () => const QrScannerScreen(),
    keywords: ['qr', 'scan', 'code'],
  ),
  _QuickAction(
    title: 'Transaction History',
    icon: HugeIconsSolid.note01,
    route: '/transactions',
    keywords: ['transaction', 'history', 'statement'],
  ),
  _QuickAction(
    title: 'Spending Insights',
    icon: HugeIconsSolid.dashboardSquare01,
    route: '/spending-insights',
    keywords: ['spending', 'budget', 'insights', 'analytics', 'budget'],
  ),
  _QuickAction(
    title: 'Round-Up Savings',
    icon: HugeIconsSolid.piggyBank,
    route: '/round-up',
    keywords: ['round', 'round-up', 'savings', 'piggy', 'acorns'],
  ),
];

// ── Universal Search Screen ─────────────────────────────────────────────────

/// The most records shown under Activity, so pages are never pushed off.
const int kSearchActivityLimit = 5;
const int kSearchChatsLimit = 5;
const int kSearchSettingsLimit = 6;

class UniversalSearchScreen extends ConsumerStatefulWidget {
  const UniversalSearchScreen({super.key});

  @override
  ConsumerState<UniversalSearchScreen> createState() =>
      _UniversalSearchScreenState();
}

class _UniversalSearchScreenState extends ConsumerState<UniversalSearchScreen> {
  final _searchController = TextEditingController();
  final _focusNode = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Launch edition: a page whose feature waits is not offered.
  List<_QuickAction> _visibleQuickActions() => [
    for (final a in _quickActions)
      if (a.route == null || !ref.read(pathWaitsProvider(a.route!))) a,
  ];

  List<_QuickAction> _matchingActions(String q) => [
    for (final a in _visibleQuickActions())
      if (a.title.toLowerCase().contains(q) ||
          a.keywords.any((k) => k.contains(q)))
        a,
  ];

  /// Records already loaded for Activity that match [q]. Nothing is built
  /// while the money lock is closed, and nothing is fetched just to search.
  List<ActivityEntry> _matchingActivity(String q, {required bool locked}) {
    if (locked) return const [];
    final items = ref.watch(transactionHistoryProvider).items;
    final out = <ActivityEntry>[];
    for (final r in items) {
      final e = ActivityEntry(r);
      final hay = [
        e.title,
        e.typeLabel,
        e.reference,
        e.record.description,
      ].join(' ').toLowerCase();
      if (hay.contains(q)) out.add(e);
      if (out.length == kSearchActivityLimit) break;
    }
    return out;
  }

  /// Settings that match, but only for a word: one letter would list most of
  /// them.
  List<SettingsDestination> _matchingSettings(String q) => q.length < 2
      ? const []
      : [
          for (final d in SettingsDestination.values)
            if (d.isCalled(q) && ref.watch(settingsOfferedProvider(d))) d,
        ].take(kSearchSettingsLimit).toList();

  /// Chats already on the phone. Groups are read only where the chat list has
  /// read them, so opening the search asks the server for nothing.
  List<InboxEntry> _matchingChats(String q) => chatsNamed([
    for (final f in ref.watch(friendProvider).friends) InboxEntry.fromFriend(f),
    if (ref.exists(groupListProvider))
      for (final g in ref.watch(groupListProvider).valueOrNull ?? const [])
        InboxEntry.fromGroup(g),
  ], q).take(kSearchChatsLimit).toList();

  void _openChat(InboxEntry chat) {
    AzamanHaptics.nav();
    final navigator = Navigator.of(context);
    navigator.pop();
    pushWithVerticalTransition(
      navigator.context,
      chat.kind == InboxKind.group
          ? GroupChatScreen(groupId: chat.id)
          : FriendChatScreen(
              friendshipId: chat.id,
              friendUsername: chat.title,
              friendId: chat.friendId ?? 0,
            ),
    );
  }

  void _openSetting(SettingsDestination d) {
    final navigator = Navigator.of(context);
    navigator.pop();
    d.open(navigator.context);
  }

  void _searchShops() {
    AzamanHaptics.nav();
    final router = GoRouter.of(context);
    final words = _query.trim();
    Navigator.of(context).pop();
    router.push(AzRoutes.businessSearchFor(words));
  }

  void _openReceipt(ActivityEntry entry) {
    AzamanHaptics.nav();
    TransactionReceiptScreen.open(context, entry);
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AzRoutes.shell);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final locked = !ref.watch(moneyAccessProvider).canViewMoney;
    final cediFirst = ref.watch(currencyProvider) == DisplayCurrency.ghs;
    final q = _query.trim().toLowerCase();

    final Widget body;
    if (q.isEmpty) {
      body = _jumpTo(tone);
    } else {
      final actions = _matchingActions(q);
      final activity = _matchingActivity(q, locked: locked);
      final chats = _matchingChats(q);
      final settings = _matchingSettings(q);
      final nothing =
          actions.isEmpty &&
          activity.isEmpty &&
          chats.isEmpty &&
          settings.isEmpty;
      body = nothing
          ? ActivityMessage(
              scene: AzStateScene.search,
              title: 'Nothing found for "${_query.trim()}"',
              body: locked
                  ? 'Chats, settings and pages are searched here. Unlock '
                        'your money to search your activity too.'
                  : 'Chats, settings, pages and your loaded activity are '
                        'searched here.',
              tone: tone,
              actionLabel: 'Look in shops and food',
              onAction: _searchShops,
            )
          : _results(tone, chats, settings, actions, activity, cediFirst);
    }

    return AzTwoToneScope(
      tone: tone,
      child: Scaffold(
        backgroundColor: tone.lowerFill,
        body: Column(
          children: [
            ColoredBox(
              color: tone.upperFill,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AzDoodleWallpaper(
                      page: DoodlePage.home,
                      ink: tone.upper.textPrimary,
                      fadeBottom: 30,
                    ),
                  ),
                  // Search has no blend band. The header and results meet
                  // at the exact bottom of the search controls.
                  Positioned.fill(
                    child: ToneTide(
                      upper: tone.upperFill,
                      lower: tone.lowerFill,
                      fromBottom: 0,
                      anchor: true,
                    ),
                  ),
                  TideArrival(
                    child: SafeArea(
                      bottom: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 12, 2),
                            child: Row(
                              children: [
                                AzFrameIconButton(
                                  key: const ValueKey('search-back'),
                                  icon: HugeIconsStroke.arrowLeft01,
                                  label: 'Back',
                                  onTap: _leave,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Semantics(
                                    header: true,
                                    child: Text(
                                      'Search',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AzText.display.copyWith(
                                        color: tone.upper.textPrimary,
                                        fontSize: 26,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            child: _field(tone),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ToneTide(
                    upper: tone.upperFill,
                    lower: tone.lowerFill,
                    fromTop: 0,
                  ),
                  TideArrival(lower: true, child: body),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(AzTwoTone tone) {
    final ink = tone.upper.textPrimary;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: ShapeDecoration(
        color: tone.chipFill,
        shape: activitySquircle(48),
      ),
      child: Row(
        children: [
          Icon(
            HugeIconsStroke.search01,
            size: 20,
            color: tone.upper.textTertiary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              textField: true,
              label: 'Search',
              child: TextField(
                key: const ValueKey('search-field'),
                controller: _searchController,
                focusNode: _focusNode,
                style: AzText.body.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w500,
                ),
                cursorColor: ink,
                decoration: InputDecoration(
                  hintText: 'Search chats, pages, settings',
                  hintStyle: AzText.body.copyWith(
                    color: tone.upper.textTertiary,
                  ),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
          ),
          if (_query.isNotEmpty)
            Semantics(
              button: true,
              label: 'Clear search',
              child: GestureDetector(
                key: const ValueKey('search-clear'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  AzamanHaptics.nav();
                  _searchController.clear();
                  setState(() => _query = '');
                },
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    HugeIconsStroke.cancel01,
                    size: 18,
                    color: tone.upper.textTertiary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _jumpTo(AzTwoTone tone) {
    final actions = _visibleQuickActions();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
      children: [
        _GroupLabel('Jump to', tone),
        for (final a in actions)
          _SearchTile(
            key: ValueKey('search-page-${a.title}'),
            icon: a.icon,
            title: a.title,
            tone: tone,
            onTap: () => _openQuickAction(context, a),
          ),
      ],
    );
  }

  Widget _results(
    AzTwoTone tone,
    List<InboxEntry> chats,
    List<SettingsDestination> settings,
    List<_QuickAction> actions,
    List<ActivityEntry> activity,
    bool cediFirst,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
      children: [
        if (chats.isNotEmpty) ...[
          _GroupLabel(SearchCategory.chats.label, tone),
          for (final chat in chats)
            _SearchTile(
              key: ValueKey('search-chat-${chat.kind.name}-${chat.id}'),
              icon: chat.kind == InboxKind.group
                  ? HugeIconsSolid.userGroup
                  : HugeIconsSolid.message01,
              title: chat.title,
              tone: tone,
              onTap: () => _openChat(chat),
            ),
        ],
        if (activity.isNotEmpty) ...[
          _GroupLabel(SearchCategory.activity.label, tone),
          for (final e in activity)
            ActivityRow(
              key: ValueKey('search-activity-${e.record.id}'),
              entry: e,
              colors: tone.lower,
              secondaryInk: tone.lowerSecondaryInk,
              cediFirst: cediFirst,
              onTap: () => _openReceipt(e),
            ),
        ],
        if (actions.isNotEmpty) ...[
          _GroupLabel(SearchCategory.pages.label, tone),
          for (final a in actions)
            _SearchTile(
              key: ValueKey('search-page-${a.title}'),
              icon: a.icon,
              title: a.title,
              tone: tone,
              onTap: () => _openQuickAction(context, a),
            ),
        ],
        if (settings.isNotEmpty) ...[
          _GroupLabel(SearchCategory.settings.label, tone),
          for (final d in settings)
            _SearchTile(
              key: ValueKey('search-setting-${d.name}'),
              icon: d.icon,
              title: d.title,
              tone: tone,
              onTap: () => _openSetting(d),
            ),
        ],
        const SizedBox(height: 8),
        _SearchTile(
          key: const ValueKey('search-shops'),
          icon: HugeIconsStroke.search01,
          title: 'Look for “${_query.trim()}” in shops and food',
          tone: tone,
          onTap: _searchShops,
        ),
      ],
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.label, this.tone);

  final String label;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: AzText.caption.copyWith(
            color: tone.lowerSecondaryInk,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }
}

// ── Search tile ──────────────────────────────────────────────────────────────

class _SearchTile extends StatelessWidget {
  const _SearchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final AzTwoTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        label: title,
        excludeSemantics: true,
        child: ScaleTap(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: ShapeDecoration(
              color: tone.lowerCard,
              shape: activitySquircle(18),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: ShapeDecoration(
                    color: ink.withValues(alpha: 0.07),
                    shape: activitySquircle(40),
                  ),
                  child: Icon(icon, size: 20, color: ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: AzText.body.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 16,
                  color: tone.lowerSecondaryInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
