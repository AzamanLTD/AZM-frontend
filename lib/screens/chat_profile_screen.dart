// =============================================================================
// CHAT PROFILE SCREEN — Phase UI-5 (2026-05-26)
//
// Reachable by tapping a user's avatar inside any chat surface (currently
// wired from `friend_chat_screen.dart`). Two-tier layout:
//
//   • IDENTITY TIER (top half)
//       - Friend avatar + username + KYC badge
//       - "Friends since" timestamp + mutual trade count
//       - Inline-editable LOCAL NICKNAME (per-friendship override)
//
//   • MEDIA & LEDGER VAULT (bottom half)
//       - Tabs: Media | Docs & Links | Tickets | Receipts
//       - Media         — chronological grid of images + videos
//       - Docs & Links  — scrollable list of documents + link previews
//       - Tickets       — list of all open/closed/cancelled tickets between
//                         the two friends (reuses Phase UI-4 dashboard data)
//       - Receipts      — immutable P2P transfer records with PDF download
// =============================================================================

import 'package:azaman/screens/chat_transactions_screen.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:azaman/screens/chat/media_viewer_screen.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/config.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/send_money_screen.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart'
    show AzStageRoundButton;
import 'package:azaman/widgets/profile/az_profile_header.dart';
import 'package:azaman/providers/chat_profile_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/ticket_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/screens/tickets/ticket_workspace_screen.dart';
import 'package:azaman/services/chat_receipt_download.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/services/ticket_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/trust_breakdown_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

class ChatProfileScreen extends ConsumerStatefulWidget {
  final String friendshipId;
  final String fallbackUsername;

  /// What Message does. Null (opened from the chat itself): go back to the
  /// chat. Callers that open the profile from elsewhere (the story dial,
  /// search) pass the way into the conversation.
  final VoidCallback? onMessage;

  const ChatProfileScreen({
    super.key,
    required this.friendshipId,
    required this.fallbackUsername,
    this.onMessage,
  });

  @override
  ConsumerState<ChatProfileScreen> createState() => _ChatProfileScreenState();
}

class _ChatProfileScreenState extends ConsumerState<ChatProfileScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 4, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(chatProfileProvider(widget.friendshipId).notifier).primeAll();
      ref.read(ticketDashboardProvider(widget.friendshipId).notifier).refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref
          .read(chatProfileProvider(widget.friendshipId).notifier)
          .discardExpired();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final files = chatProfileProvider(widget.friendshipId);
    final state = ref.watch(files);
    final profile = state.profile;

    return Scaffold(
      backgroundColor: profile == null ? Colors.transparent : colors.background,
      appBar: profile != null
          ? null
          : AppBar(
              backgroundColor: colors.surface,
              elevation: 0,
              iconTheme: IconThemeData(color: colors.textPrimary),
              title: Text(
                'Chat Profile',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
      body: state.profileLoading && profile == null
          ? const AzLoadingRows()
          : (profile == null
                ? _ErrorRetry(
                    error: chatProfileErrorMessage(state.error),
                    onRetry: () => ref
                        .read(chatProfileProvider(widget.friendshipId).notifier)
                        .primeAll(),
                    colors: colors,
                  )
                : NestedScrollView(
                    headerSliverBuilder: (_, _) => [
                      SliverToBoxAdapter(child: _header(profile, colors)),
                    ],
                    body: SafeArea(
                      bottom: false,
                      child: Column(
                        children: [
                          _VaultTabStrip(
                            controller: _tabController,
                            colors: colors,
                            extraTabs: [
                              // Phase UI-POLISH (2026-05-26): show counts
                              // on Tickets + Receipts tabs so users can
                              // see how much history exists in each at a
                              // glance.
                              _CountedTab(
                                label: 'Tickets',
                                count:
                                    ref
                                        .watch(
                                          ticketDashboardProvider(
                                            widget.friendshipId,
                                          ),
                                        )
                                        .openTickets
                                        .length +
                                    ref
                                        .watch(
                                          ticketDashboardProvider(
                                            widget.friendshipId,
                                          ),
                                        )
                                        .closedTickets
                                        .length +
                                    ref
                                        .watch(
                                          ticketDashboardProvider(
                                            widget.friendshipId,
                                          ),
                                        )
                                        .cancelledTickets
                                        .length,
                              ),
                              _CountedTab(
                                label: 'Receipts',
                                count: state.receiptItems.length,
                              ),
                            ],
                          ),
                          Expanded(
                            child: TabBarView(
                              controller: _tabController,
                              children: [
                                _MediaTab(provider: files),
                                _DocsLinksTab(provider: files),
                                _TicketsTab(
                                  friendshipId: widget.friendshipId,
                                  friendUsername: profile.friend.name,
                                ),
                                _ReceiptsTab(
                                  friendshipId: widget.friendshipId,
                                  controller: _tabController,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )),
    );
  }

  // ── the profile header (shared with your own profile) ───────────────────

  Widget _header(ChatProfileResponse profile, AzamanColors colors) {
    final f = profile.friend;
    final username = f.name.isNotEmpty ? f.name : widget.fallbackUsername;
    final nickname = profile.myNicknameForFriend;
    final hasNickname = nickname != null && nickname.isNotEmpty;
    final kycVerified = f.kycStatus == 'VERIFIED';
    final sendWaits =
        !LaunchEdition.externalRecords &&
        ref.watch(featureLockedProvider(LaunchFeature.send));
    return AzProfileHeader(
      seed: f.id,
      name: hasNickname ? nickname : username,
      handle: PersonName.handle(f.username),
      avatarUrl: f.profilePictureUrl,
      verified: f.isVerifiedVendor || kycVerified,
      verifiedTooltip: f.isVerifiedVendor ? 'Verified vendor' : 'Verified',
      badge: f.badge,
      onBack: () => Navigator.of(context).maybePop(),
      trailing: AzStageRoundButton(
        key: const ValueKey('profile-more'),
        icon: HugeIconsStroke.moreHorizontal,
        onTap: () => _openMore(profile),
        semanticsLabel: 'More',
      ),
      chips: [
        if (ref.watch(isBlockedProvider(f.id)))
          AzProfileChip(
            icon: HugeIconsStroke.userBlock01,
            label: 'Blocked',
            tone: colors.danger,
          ),
        AzProfileChip(
          icon: HugeIconsStroke.agreement01,
          label: 'Friends since ${_monthYear(profile.friendSince)}',
        ),
        if (f.isVerifiedVendor)
          AzProfileChip(
            icon: HugeIconsStroke.store01,
            label: 'Verified vendor',
            tone: colors.accent,
          )
        else if (kycVerified)
          AzProfileChip(
            icon: HugeIconsStroke.checkmarkBadge01,
            label: 'Verified',
            tone: colors.success,
          ),
        if (f.loyaltyTier != null && f.loyaltyTier!.isNotEmpty)
          AzProfileChip(
            icon: HugeIconsStroke.award02,
            label: _title(f.loyaltyTier!),
          ),
      ],
      stats: [
        AzProfileStat(
          value: '${f.completedTransactions}',
          label: 'Completed',
          onTap: () => _showTrustBreakdown(profile),
        ),
        AzProfileStat(
          value: f.rating != null ? f.rating!.toStringAsFixed(1) : '\u2014',
          label: 'Rating',
        ),
        AzProfileStat(
          value: '${profile.mutualTradesCompleted}',
          label: 'Mutual',
        ),
      ],
      actions: [
        // Launch edition: Send does not appear while it waits.
        if (!sendWaits)
          AzProfileAction(
            key: const ValueKey('profile-send'),
            label: 'Send',
            icon: HugeIconsStroke.arrowUp02,
            primary: true,
            onTap: () => _send(profile),
          ),
        AzProfileAction(
          key: const ValueKey('profile-message'),
          label: 'Message',
          icon: HugeIconsStroke.message01,
          primary: sendWaits,
          onTap: () {
            AzamanHaptics.nav();
            if (widget.onMessage != null) {
              widget.onMessage!();
            } else {
              Navigator.of(context).maybePop();
            }
          },
        ),
        AzProfileAction(
          key: const ValueKey('profile-transactions'),
          label: 'Transactions',
          icon: HugeIconsStroke.invoice01,
          onTap: () => ChatTransactionsScreen.open(
            context,
            chatId: widget.friendshipId,
            peerName: f.name,
          ),
        ),
      ],
    );
  }

  /// Send to this friend: the shared money stage, behind the money lock.
  void _send(ChatProfileResponse profile) {
    AzamanHaptics.nav();
    final f = profile.friend;
    final name = f.name.isNotEmpty ? f.name : widget.fallbackUsername;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MoneyRouteGuard(
          child: !LaunchEdition.externalRecords
              ? SendMoneyScreen.toFriend(
                  recipient: SendRecipient.friend(
                    username: f.username.isNotEmpty ? f.username : name,
                    displayName: f.displayName,
                    friendshipId: widget.friendshipId,
                  ),
                )
              : ExternalPaymentsScreen(
                  friendshipId: widget.friendshipId,
                  friendName: name,
                  avatarUrl: f.profilePictureUrl,
                  initialKind: 'SEND',
                ),
        ),
      ),
    );
  }

  Future<void> _openMore(ChatProfileResponse profile) async {
    AzamanHaptics.toggle();
    final colors = ref.read(themeProvider).colors;
    final person = SafetyPerson(
      id: profile.friend.id,
      name: profile.friend.name.isNotEmpty
          ? profile.friend.name
          : widget.fallbackUsername,
      avatarUrl: profile.friend.profilePictureUrl,
    );
    final blocked = ref.read(isBlockedProvider(person.id));
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(
                HugeIconsStroke.pencilEdit02,
                color: colors.textPrimary,
              ),
              title: Text(
                'Set nickname',
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(sheet, 'nickname'),
            ),
            ListTile(
              leading: Icon(
                HugeIconsStroke.checkmarkCircle02,
                color: colors.textPrimary,
              ),
              title: Text(
                'How trust is counted',
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(sheet, 'trust'),
            ),
            ListTile(
              key: const ValueKey('profile-report'),
              leading: Icon(HugeIconsStroke.flag01, color: colors.textPrimary),
              title: Text(
                'Report',
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(sheet, 'report'),
            ),
            if (blocked)
              ListTile(
                key: const ValueKey('profile-unblock'),
                leading: Icon(
                  HugeIconsStroke.userCheck01,
                  color: colors.textPrimary,
                ),
                title: Text(
                  'Unblock',
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () => Navigator.pop(sheet, 'unblock'),
              )
            else
              ListTile(
                key: const ValueKey('profile-block'),
                leading: Icon(
                  HugeIconsStroke.userBlock01,
                  color: colors.danger,
                ),
                title: Text('Block', style: TextStyle(color: colors.danger)),
                onTap: () => Navigator.pop(sheet, 'block'),
              ),
            ListTile(
              key: const ValueKey('profile-remove-friend'),
              leading: Icon(HugeIconsStroke.userRemove01, color: colors.danger),
              title: Text(
                'Remove friend',
                style: TextStyle(color: colors.danger),
              ),
              onTap: () => Navigator.pop(sheet, 'remove'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'nickname':
        await _editNickname(profile);
      case 'trust':
        _showTrustBreakdown(profile);
      case 'report':
        await showReportSheet(
          context,
          target: ReportTarget(ReportTargetType.user, '${person.id}'),
          reportWhat: person.shownName,
          person: person,
        );
      case 'block':
        await blockPerson(context, person);
      case 'unblock':
        await unblockPerson(context, person);
      case 'remove':
        await _confirmRemove(profile);
    }
  }

  /// Removing a friend ends the chat and the money rail between you; it is
  /// confirmed first and never silent.
  Future<void> _confirmRemove(ChatProfileResponse profile) async {
    final name = profile.friend.name.isNotEmpty
        ? profile.friend.name
        : widget.fallbackUsername;
    final ok = await AzamanConfirmSheet.show(
      context,
      title: 'Remove $name?',
      message:
          'You will no longer be friends. To chat or send money again, one of you has to send a new friend request.',
      confirmLabel: 'Remove',
      cancelLabel: 'Cancel',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final token = ref.read(authProvider).user?.token;
    if (token == null) return;
    bool removed = false;
    try {
      removed = await FriendService().removeFriend(widget.friendshipId, token);
    } catch (_) {
      removed = false;
    }
    if (!mounted) return;
    if (removed) {
      AzamanHaptics.confirm();
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(azMessage('Could not remove this friend. Try again.'));
    }
  }

  String _monthYear(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.year}';
  }

  String _title(String raw) => raw.isEmpty
      ? raw
      : raw[0].toUpperCase() +
            raw.substring(1).toLowerCase().replaceAll('_', ' ');

  Future<void> _editNickname(ChatProfileResponse profile) async {
    final colors = ref.read(themeProvider).colors;
    final controller = TextEditingController(
      text: profile.myNicknameForFriend ?? '',
    );
    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          'Set nickname',
          style: TextStyle(color: colors.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A custom nickname for ${profile.friend.name}, visible only to you. Leave blank to clear.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLength: 40,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: colors.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'e.g. "Mom" / "Trade buddy"',
                hintStyle: TextStyle(color: colors.textTertiary, fontSize: 13),
                filled: true,
                fillColor: colors.card,
                counterText: '',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colors.accent, width: 1.2),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: Text('Cancel', style: TextStyle(color: colors.textTertiary)),
          ),
          if (profile.myNicknameForFriend != null &&
              profile.myNicknameForFriend!.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(ctx, '__CLEAR__'),
              child: Text('Clear', style: TextStyle(color: colors.danger)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(
              'Save',
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
    if (result == null) return; // user cancelled
    AzamanHaptics.confirm();
    final value = result == '__CLEAR__' ? null : result;
    await ref
        .read(chatProfileProvider(widget.friendshipId).notifier)
        .setNickname(value);
  }

  // Phase UI-7 (2026-05-27): tap-popup with the per-category trust
  // breakdown. Same widget the chat AppBar opens, but driven from the
  // already-loaded profile data so it's instant (no extra round-trip).
  void _showTrustBreakdown(ChatProfileResponse profile) {
    AzamanHaptics.toggle();
    final f = profile.friend;
    showTrustBreakdownSheet(
      context,
      username: f.name,
      breakdown:
          f.completedTransactionsBreakdown ??
          TrustBreakdown(
            // Older BE without the breakdown field: the trade count we know of,
            // and transfers and tickets unknown ("\u2014"), never a made-up 0.
            tradesCompleted: f.tradesCompleted,
            completedTransfers: null,
            closedTickets: null,
          ),
      rating: f.rating,
      positiveReviews: f.positiveReviews,
      negativeReviews: f.negativeReviews,
      isVerifiedVendor: f.isVerifiedVendor,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SHARED FILES
// ─────────────────────────────────────────────────────────────────────────────
typedef _FilesProvider =
    AutoDisposeStateNotifierProvider<ChatProfileNotifier, ChatProfileState>;

bool _hasAccess(ChatProfileNotifier owner, ChatProfileState state) =>
    owner.isGroup
    ? state.groupAccess && state.error == null
    : state.profile != null;

String? _confirmedMember(AuthProvider auth) =>
    auth.isAuthenticated && !auth.sessionUnconfirmed ? auth.user?.id : null;

/// Used inside the group profile's existing full-height sheet.
class GroupFilesTabs extends ConsumerWidget {
  const GroupFilesTabs({
    super.key,
    required this.groupId,
    required this.account,
  });

  final String groupId;
  final String account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = ref.watch(authProvider.select(_confirmedMember));
    if (member != account || account.isEmpty || groupId.trim().isEmpty) {
      return const _GroupFilesUnavailable();
    }
    return _GroupFilesBody(
      key: ValueKey((groupId, account)),
      provider: groupFilesProvider(groupId),
      account: account,
    );
  }
}

class _GroupFilesUnavailable extends StatelessWidget {
  const _GroupFilesUnavailable();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(20),
      child: Text(
        'These group files are no longer available.',
        textAlign: TextAlign.center,
      ),
    ),
  );
}

class _GroupFilesBody extends ConsumerStatefulWidget {
  const _GroupFilesBody({
    super.key,
    required this.provider,
    required this.account,
  });
  final _FilesProvider provider;
  final String account;

  @override
  ConsumerState<_GroupFilesBody> createState() => _GroupFilesBodyState();
}

class _GroupFilesBodyState extends ConsumerState<_GroupFilesBody>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _confirmedMember(ref.read(authProvider)) != widget.account) {
        return;
      }
      final state = ref.read(widget.provider);
      if (state.error == null && !state.mediaLoading && !state.docsLoading) {
        ref.read(widget.provider.notifier).primeAll();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted ||
        _confirmedMember(ref.read(authProvider)) != widget.account) {
      return;
    }
    final notifier = ref.read(widget.provider.notifier);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      notifier.suspendGroup();
    } else if (state == AppLifecycleState.resumed) {
      notifier.resumeGroup();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(widget.provider);
    final colors = ref.watch(themeProvider).colors;
    if (state.error != null) return const _GroupFilesUnavailable();
    if (!state.groupAccess) {
      if (state.mediaLoading ||
          state.docsLoading ||
          (state.mediaError == null && state.docsError == null)) {
        return const AzLoadingRows();
      }
      return _ErrorRetry(
        heading: 'Could not load group files',
        error: 'Check your connection and try again.',
        onRetry: ref.read(widget.provider.notifier).primeAll,
        colors: colors,
      );
    }
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          _VaultTabStrip(colors: colors),
          Expanded(
            child: TabBarView(
              children: [
                _MediaTab(provider: widget.provider),
                _DocsLinksTab(provider: widget.provider),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VaultTabStrip extends StatelessWidget {
  const _VaultTabStrip({
    required this.colors,
    this.controller,
    this.extraTabs = const [],
  });

  final AzamanColors colors;
  final TabController? controller;
  final List<Widget> extraTabs;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        controller: controller,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        labelPadding: const EdgeInsets.symmetric(horizontal: 10),
        indicator: BoxDecoration(
          color: colors.accent,
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: colors.isDark ? Colors.black : Colors.white,
        unselectedLabelColor: colors.textSecondary,
        labelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        dividerColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.all(Colors.transparent),
        onTap: (_) => AzamanHaptics.toggle(),
        tabs: [
          const Tab(height: 48, text: 'Media'),
          const Tab(height: 48, text: 'Docs & Links'),
          ...extraTabs,
        ],
      ),
    );
  }
}

class _MediaTab extends ConsumerWidget {
  final _FilesProvider provider;
  const _MediaTab({required this.provider});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(provider);
    final colors = ref.watch(themeProvider).colors;
    final notifier = ref.watch(provider.notifier);

    if (state.mediaLoading && state.mediaItems.isEmpty) {
      return const AzLoadingRows();
    }
    final gallery = sharedChatGallery(state.mediaItems);
    if (gallery.isEmpty && !state.mediaHasMore && state.mediaError != null) {
      return _ErrorRetry(
        heading: 'Could not load media',
        error: 'Check your connection and try again.',
        onRetry: notifier.refreshMedia,
        colors: colors,
      );
    }
    if (!state.mediaHasMore &&
        state.mediaItems.every((item) => item.isExpired)) {
      return _EmptyVault(
        icon: HugeIconsStroke.image01,
        label: 'No shared media yet.',
        colors: colors,
        onRefresh: notifier.refreshMedia,
      );
    }
    if (gallery.isEmpty && !state.mediaHasMore) {
      return _ErrorRetry(
        heading: 'Shared media is unavailable',
        error: 'Refresh to check again.',
        onRetry: notifier.refreshMedia,
        colors: colors,
      );
    }
    return AzPullToRefresh(
      onRefresh: notifier.refreshMedia,
      color: colors.accent,
      backgroundColor: colors.card,
      child: CustomScrollView(
        key: PageStorageKey(('media', provider)),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemCount: gallery.length,
              itemBuilder: (_, i) => _MediaTile(
                key: ValueKey(_vaultId(gallery[i].origin)),
                provider: provider,
                gallery: gallery,
                index: i,
                colors: colors,
              ),
            ),
          ),
          if (state.mediaHasMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: _LoadMoreButton(
                  label: 'Show older media',
                  failed: state.mediaError != null,
                  isLoading: state.mediaLoadingMore || state.mediaLoading,
                  colors: colors,
                  onTap: notifier.loadMoreMedia,
                ),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ),
    );
  }
}

Uri? sharedWebLink(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

/// Filter before building the grid so the tapped position is also the
/// starting position when swiping through this conversation.
typedef SharedMediaEntry = ({
  MediaViewerItem media,
  bool ticket,
  VaultItem origin,
});

(String, String?, String) _vaultId(VaultItem item) =>
    (item.source, item.ticketId, item.id);

List<SharedMediaEntry> sharedChatGallery(List<VaultItem> items) {
  final gallery = <SharedMediaEntry>[];
  for (final item in items) {
    if (item.isExpired) continue;
    if (item.type != 'IMAGE' && item.type != 'VIDEO') continue;
    final raw = item.mediaUrl?.trim() ?? '';
    if (raw.isEmpty) continue;
    final uri = Uri.tryParse(raw);
    if (uri == null) continue;
    final resolved = uri.hasScheme
        ? sharedWebLink(raw)
        : uri.hasAuthority || raw.contains('\\')
        ? null
        : Uri.parse(AppConfig.apiUrl).resolve('/').resolveUri(uri);
    if (resolved == null) continue;
    gallery.add((
      media: MediaViewerItem(
        url: resolved.toString(),
        type: item.type,
        caption: item.content,
      ),
      ticket: item.source == 'TICKET',
      origin: item,
    ));
  }
  return gallery;
}

class _MediaTile extends ConsumerWidget {
  final _FilesProvider provider;
  final List<SharedMediaEntry> gallery;
  final int index;
  final AzamanColors colors;
  const _MediaTile({
    super.key,
    required this.provider,
    required this.gallery,
    required this.index,
    required this.colors,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = gallery[index].media;
    final url = item.url;
    final action = switch (item.type) {
      'IMAGE' => 'Open photo',
      'VIDEO' => 'Open video',
      _ => 'Open file',
    };
    return Semantics(
      button: true,
      label: gallery[index].ticket ? '$action from ticket' : action,
      child: GestureDetector(
        onTap: () async {
          final owner = ref.read(provider.notifier);
          final auth = ref.read(authProvider);
          final account = owner.isGroup
              ? _confirmedMember(auth)
              : auth.user?.id;
          final current = ref.read(provider);
          final selected = gallery[index].origin;
          if (account == null ||
              account.isEmpty ||
              !_hasAccess(owner, current) ||
              selected.isExpired ||
              !current.mediaItems.contains(selected)) {
            return;
          }
          HapticFeedback.lightImpact();
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => _VaultViewer(
                provider: provider,
                account: account,
                owner: owner,
                gallery: gallery,
                index: index,
              ),
            ),
          );
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.type == 'IMAGE')
                AzamanNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Container(
                    color: colors.card,
                    alignment: Alignment.center,
                    child: Icon(
                      HugeIconsStroke.image01,
                      color: colors.textTertiary,
                      size: 22,
                    ),
                  ),
                )
              else
                Container(
                  color: colors.card,
                  alignment: Alignment.center,
                  child: Icon(
                    item.type == 'VIDEO'
                        ? HugeIconsStroke.playCircle
                        : HugeIconsStroke.image01,
                    color: colors.textTertiary,
                    size: 28,
                  ),
                ),
              if (item.type == 'VIDEO')
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      HugeIconsStroke.playCircle,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              if (gallery[index].ticket)
                Positioned(
                  top: 4,
                  left: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        'TICKET',
                        style: TextStyle(
                          color: colors.isDark ? Colors.black : Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// Preserve the opened order across pagination. A removed or expired item
// must disappear without silently switching the viewer to another photo.
class _VaultViewer extends ConsumerStatefulWidget {
  final _FilesProvider provider;
  final String account;
  final ChatProfileNotifier owner;
  final List<SharedMediaEntry> gallery;
  final int index;
  const _VaultViewer({
    required this.provider,
    required this.account,
    required this.owner,
    required this.gallery,
    required this.index,
  });

  @override
  ConsumerState<_VaultViewer> createState() => _VaultViewerState();
}

class _VaultViewerState extends ConsumerState<_VaultViewer> {
  late List<SharedMediaEntry> _retained = widget.gallery;
  late SharedMediaEntry _selected = widget.gallery[widget.index];

  String? _account(AuthProvider auth) =>
      widget.owner.isGroup ? _confirmedMember(auth) : auth.user?.id;

  // Do not hand a download off to another app if access changed while
  // waiting for the bytes, even before the next Flutter frame.
  bool _permitted(MediaViewerItem item) {
    if (!mounted || _account(ref.read(authProvider)) != widget.account) {
      return false;
    }
    final provider = widget.provider;
    if (!identical(ref.read(provider.notifier), widget.owner)) return false;
    final state = ref.read(provider);
    return _hasAccess(widget.owner, state) &&
        _retained.any(
          (entry) =>
              identical(entry.media, item) &&
              !entry.origin.isExpired &&
              state.mediaItems.contains(entry.origin),
        );
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final account = ref.watch(authProvider.select(_account));
    final state =
        account == widget.account &&
            identical(ref.watch(provider.notifier), widget.owner)
        ? ref.watch(provider)
        : null;
    if (state == null || !_hasAccess(widget.owner, state)) {
      _retained = const [];
    } else {
      final live = state.mediaItems.toSet();
      _retained = _retained
          .where(
            (entry) => live.contains(entry.origin) && !entry.origin.isExpired,
          )
          .toList(growable: false);
    }
    final items = _retained;
    final index = items.indexOf(_selected);
    if (index < 0) {
      return Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: const Center(child: Text('This media is no longer available.')),
      );
    }
    return MediaViewerScreen(
      key: ValueKey(items.length),
      items: items.map((entry) => entry.media).toList(growable: false),
      initialIndex: index,
      heroTag: 'vault-${widget.index}',
      onPageChanged: (page) => _selected = items[page],
      canExport: _permitted,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DOCS & LINKS TAB
// ─────────────────────────────────────────────────────────────────────────────
class _DocsLinksTab extends ConsumerWidget {
  final _FilesProvider provider;
  const _DocsLinksTab({required this.provider});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(provider);
    final colors = ref.watch(themeProvider).colors;
    final notifier = ref.watch(provider.notifier);
    final account = notifier.isGroup
        ? ref.watch(authProvider.select(_confirmedMember))
        : null;

    if (state.docsLoading && state.docsLinkItems.isEmpty) {
      return const AzLoadingRows();
    }
    final docs = state.docsLinkItems
        .where((item) => !item.isExpired)
        .toList(growable: false);
    if (docs.isEmpty && !state.docsHasMore && state.docsError != null) {
      return _ErrorRetry(
        heading: 'Could not load documents and links',
        error: 'Check your connection and try again.',
        onRetry: notifier.refreshDocsLinks,
        colors: colors,
      );
    }
    if (docs.isEmpty && !state.docsHasMore) {
      return _EmptyVault(
        icon: HugeIconsStroke.link01,
        label: 'No shared documents or links yet.',
        colors: colors,
        onRefresh: notifier.refreshDocsLinks,
      );
    }
    return AzPullToRefresh(
      onRefresh: notifier.refreshDocsLinks,
      color: colors.accent,
      backgroundColor: colors.card,
      child: ListView.separated(
        key: PageStorageKey(('docs', provider)),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        itemCount: docs.length + (state.docsHasMore ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          if (i == docs.length) {
            return _LoadMoreButton(
              label: 'Show older documents and links',
              failed: state.docsError != null,
              isLoading: state.docsLoadingMore || state.docsLoading,
              colors: colors,
              onTap: notifier.loadMoreDocsLinks,
            );
          }
          final item = docs[i];
          return _DocLinkRow(
            key: ValueKey(_vaultId(item)),
            item: item,
            colors: colors,
            canOpen: () {
              if (notifier.isGroup &&
                  (account == null ||
                      _confirmedMember(ref.read(authProvider)) != account)) {
                return false;
              }
              return !item.isExpired &&
                  identical(ref.read(provider.notifier), notifier) &&
                  _hasAccess(notifier, ref.read(provider)) &&
                  ref.read(provider).docsLinkItems.contains(item);
            },
          );
        },
      ),
    );
  }
}

class _DocLinkRow extends StatelessWidget {
  final VaultItem item;
  final AzamanColors colors;
  final bool Function() canOpen;
  const _DocLinkRow({
    super.key,
    required this.item,
    required this.colors,
    required this.canOpen,
  });

  @override
  Widget build(BuildContext context) {
    if (item.type == 'LINK') {
      final preview = item.linkPreview ?? const {};
      final title = preview['title']?.toString() ?? item.content ?? 'Link';
      final siteName = preview['siteName']?.toString();
      final url = item.content ?? '';
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          if (!canOpen()) return;
          final uri = sharedWebLink(url);
          if (uri != null) {
            try {
              if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                return;
              }
            } catch (_) {
              // No compatible browser is available.
            }
          }
          if (context.mounted && canOpen()) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(azMessage('Could not open this link.'));
          }
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.divider),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  HugeIconsStroke.link01,
                  color: colors.accent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (siteName != null && siteName.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          siteName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                HugeIconsStroke.share01,
                color: colors.textTertiary,
                size: 16,
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ChatMediaBubble(
        canOpenDocument: canOpen,
        isMe: false,
        ink: colors.textPrimary,
        payload: ChatMediaPayload(
          type: 'DOCUMENT',
          messageId: item.id,
          caption: item.content,
          url: item.mediaUrl,
          mimeType: item.mediaMimeType,
          size: item.mediaSize,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TICKETS TAB (reuses ticketDashboardProvider from Phase UI-4)
// ─────────────────────────────────────────────────────────────────────────────
class _TicketsTab extends ConsumerWidget {
  final String friendshipId;
  final String friendUsername;
  const _TicketsTab({required this.friendshipId, required this.friendUsername});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final state = ref.watch(ticketDashboardProvider(friendshipId));
    final notifier = ref.read(ticketDashboardProvider(friendshipId).notifier);

    final all = <Ticket>[
      ...state.openTickets,
      ...state.closedTickets,
      ...state.cancelledTickets,
    ]..sort((a, b) => b.lastActivityAt.compareTo(a.lastActivityAt));

    if (state.isLoading && all.isEmpty) {
      return const AzLoadingRows(rows: 3);
    }
    if (all.isEmpty && state.error != null) {
      return _ErrorRetry(
        heading: 'Could not load tickets',
        error: 'Check your connection and try again.',
        onRetry: notifier.refresh,
        colors: colors,
      );
    }
    if (all.isEmpty) {
      return _EmptyVault(
        icon: HugeIconsStroke.ticket01,
        label: 'No tickets between you yet.',
        colors: colors,
        onRefresh: notifier.refresh,
      );
    }
    return AzPullToRefresh(
      onRefresh: notifier.refresh,
      color: colors.accent,
      backgroundColor: colors.card,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        itemCount: all.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          final t = all[i];
          return _TicketRow(
            ticket: t,
            colors: colors,
            friendUsername: friendUsername,
          );
        },
      ),
    );
  }
}

class _TicketRow extends StatelessWidget {
  final Ticket ticket;
  final String friendUsername;
  final AzamanColors colors;
  const _TicketRow({
    required this.ticket,
    required this.friendUsername,
    required this.colors,
  });

  Color get _statusColor {
    switch (ticket.status) {
      case TicketStatus.open:
        return colors.success;
      case TicketStatus.closed:
        return colors.textTertiary;
      case TicketStatus.cancelled:
        return colors.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => pushWithVerticalTransition(
        context,
        TicketWorkspaceScreen(
          ticketId: ticket.id,
          friendUsername: friendUsername,
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.divider),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                HugeIconsStroke.ticket01,
                color: colors.accent,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ticket.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          ticket.status.label.toUpperCase(),
                          style: TextStyle(
                            color: _statusColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${ticket.type.label} · ${ticket.targetAmount.toStringAsFixed(2)} ${ticket.targetCurrency}',
                    style: TextStyle(color: colors.textSecondary, fontSize: 11),
                  ),
                ],
              ),
            ),
            Icon(
              HugeIconsStroke.arrowRight02,
              color: colors.textTertiary,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// RECEIPTS TAB (immutable P2P transfer history with PDF download)
// ─────────────────────────────────────────────────────────────────────────────
class _ReceiptsTab extends ConsumerStatefulWidget {
  final String friendshipId;
  final TabController controller;
  const _ReceiptsTab({required this.friendshipId, required this.controller});

  @override
  ConsumerState<_ReceiptsTab> createState() => _ReceiptsTabState();
}

class _ReceiptsTabState extends ConsumerState<_ReceiptsTab> {
  final Set<String> _downloading = {};

  Future<void> _downloadReceipt(ReceiptItem r) async {
    if (r.downloadUrl == null ||
        _downloading.contains(r.id) ||
        r.friendshipId != widget.friendshipId) {
      return;
    }
    final downloads = ref.read(chatReceiptDownloadsProvider);
    bool visible() =>
        mounted &&
        downloads.active &&
        widget.controller.index == 3 &&
        !widget.controller.indexIsChanging &&
        widget.controller.offset.abs() < .01 &&
        widget.friendshipId == r.friendshipId &&
        ModalRoute.of(context)?.isCurrent == true &&
        ref
            .read(chatProfileProvider(widget.friendshipId))
            .receiptItems
            .contains(r);
    if (!visible()) return;
    setState(() => _downloading.add(r.id));
    try {
      await downloads.open(r, visible: visible);
    } catch (_) {
      if (mounted && visible()) {
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage(
            'Could not open this receipt. Check your connection and PDF viewer.',
            kind: AzMessageKind.problem,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading.remove(r.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatProfileProvider(widget.friendshipId));
    final colors = ref.watch(themeProvider).colors;
    final notifier = ref.read(
      chatProfileProvider(widget.friendshipId).notifier,
    );

    if (state.receiptsLoading && state.receiptItems.isEmpty) {
      return const AzLoadingRows();
    }
    if (state.receiptItems.isEmpty && state.receiptsError != null) {
      return _ErrorRetry(
        heading: 'Could not load receipts',
        error: 'Check your connection and try again.',
        onRetry: notifier.refreshReceipts,
        colors: colors,
      );
    }
    if (state.receiptItems.isEmpty) {
      return _EmptyVault(
        icon: HugeIconsStroke.invoice01,
        label: 'No shared receipts yet.',
        sublabel: 'Receipts for transfers between you will appear here.',
        colors: colors,
        onRefresh: notifier.refreshReceipts,
      );
    }
    return AzPullToRefresh(
      onRefresh: notifier.refreshReceipts,
      color: colors.accent,
      backgroundColor: colors.card,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        // +1 for the optional "Load more" footer when more pages exist.
        itemCount: state.receiptItems.length + (state.receiptsHasMore ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          if (i >= state.receiptItems.length) {
            return _LoadMoreButton(
              isLoading: state.receiptsLoadingMore,
              colors: colors,
              onTap: notifier.loadMoreReceipts,
            );
          }
          final r = state.receiptItems[i];
          return _ReceiptRow(
            receipt: r,
            colors: colors,
            isDownloading: _downloading.contains(r.id),
            onDownload: () => _downloadReceipt(r),
          );
        },
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  final ReceiptItem receipt;
  final AzamanColors colors;
  final bool isDownloading;
  final VoidCallback onDownload;
  const _ReceiptRow({
    required this.receipt,
    required this.colors,
    required this.isDownloading,
    required this.onDownload,
  });

  Color get _statusColor {
    switch (receipt.status) {
      case 'COMPLETED':
        return colors.success;
      case 'PENDING':
        return colors.warning;
      case 'DECLINED':
        return colors.danger;
      case 'FAILED':
        return colors.danger;
      case 'INSUFFICIENT_FUNDS':
        return colors.danger;
      default:
        return colors.textTertiary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSent = receipt.direction == 'SENT';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.divider),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: (isSent ? colors.warning : colors.success).withValues(
                alpha: 0.12,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              isSent ? HugeIconsStroke.arrowUp02 : HugeIconsStroke.arrowDown02,
              color: isSent ? colors.warning : colors.success,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${isSent ? "Sent" : "Received"} ${receipt.amount.toStringAsFixed(2)} ${receipt.currency}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        receipt.status,
                        style: TextStyle(
                          color: _statusColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                if (receipt.reference != null && receipt.reference!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      receipt.reference!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    _relativeTime(receipt.createdAt),
                    style: TextStyle(color: colors.textTertiary, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          if (receipt.isCompleted && receipt.downloadUrl != null)
            IconButton(
              onPressed: isDownloading ? null : onDownload,
              icon: isDownloading
                  ? AzTurning(size: 16, color: colors.accent)
                  : Icon(
                      HugeIconsStroke.download04,
                      color: colors.accent,
                      size: 18,
                    ),
              tooltip: 'Download receipt PDF',
            ),
        ],
      ),
    );
  }

  String _relativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared empty / error placeholders
// ─────────────────────────────────────────────────────────────────────────────
class _EmptyVault extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? sublabel;
  final AzamanColors colors;
  final Future<void> Function() onRefresh;
  const _EmptyVault({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onRefresh,
    this.sublabel,
  });

  @override
  Widget build(BuildContext context) {
    return AzPullToRefresh(
      onRefresh: onRefresh,
      color: colors.accent,
      backgroundColor: colors.card,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        padding: const EdgeInsets.all(40),
        children: [
          const SizedBox(height: 60),
          Icon(icon, color: colors.textTertiary, size: 44),
          const SizedBox(height: 10),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (sublabel != null) ...[
            const SizedBox(height: 6),
            Text(
              sublabel!,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textTertiary, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

/// A sentence a member can act on. The raw exception text (a class name, a
/// socket error, a status code) never reaches the screen.
@visibleForTesting
String chatProfileErrorMessage(String? raw) {
  final text = (raw ?? '').toLowerCase();
  final offline =
      text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('clientexception') ||
      text.contains('timeout') ||
      text.contains('connection') ||
      text.contains('network');
  return offline
      ? 'Check your connection and try again.'
      : 'Something went wrong on our side. Try again in a moment.';
}

class _ErrorRetry extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;
  final AzamanColors colors;
  final String heading;
  const _ErrorRetry({
    this.heading = 'Could not load profile',
    required this.error,
    required this.onRetry,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(HugeIconsStroke.alertCircle, color: colors.danger, size: 36),
            const SizedBox(height: 10),
            Text(
              heading,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const ValueKey('chat-profile-retry'),
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(72, 48),
                side: BorderSide(color: colors.accent.withValues(alpha: 0.4)),
              ),
              child: Text('Retry', style: TextStyle(color: colors.accent)),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Custom tab widget that renders a label + a small count chip when count>0.
// Used by the Tickets and Receipts tabs in the vault.
// ─────────────────────────────────────────────────────────────────────────────
class _CountedTab extends StatelessWidget {
  final String label;
  final int count;
  const _CountedTab({required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    return Tab(
      height: 48,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                count > 99 ? '99+' : '$count',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared footer for vault tabs. A failed page keeps prior entries visible.
// ─────────────────────────────────────────────────────────────────────────────
class _LoadMoreButton extends StatelessWidget {
  final bool isLoading;
  final AzamanColors colors;
  final VoidCallback onTap;
  final String label;
  final bool failed;
  const _LoadMoreButton({
    required this.isLoading,
    required this.colors,
    required this.onTap,
    this.label = 'Load more',
    this.failed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: OutlinedButton(
        onPressed: isLoading ? null : onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(72, 48),
          side: BorderSide(color: colors.accent.withValues(alpha: 0.4)),
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: isLoading
            ? Semantics(
                label: 'Loading',
                liveRegion: true,
                child: AzTurning(size: 16, color: colors.accent),
              )
            : Text(
                failed ? 'Retry · ${label.toLowerCase()}' : label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
      ),
    );
  }
}
