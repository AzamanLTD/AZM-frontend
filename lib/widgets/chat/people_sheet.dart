// =============================================================================
// AZAMAN — PEOPLE
//
// Chat is about conversations; this sheet is about who. It comes up from the
// circle beside the Chat pill and goes away with a swipe down (owner, 25 Dec
// 2026; Agent's Brain 45). It replaces the two circles, contacts and friend
// requests, that stood at the top of Chat.
//
//   Find · My code · Scan · Nearby    the ways to meet somebody
//   Asking to connect                 answered here, one tap each
//   Your people                       a tap opens the chat
//
// An answer shows as done only when the server said yes; what went wrong is
// said on that person's own row.
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/contacts_screen.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_create_screen.dart';
import 'package:azaman/screens/presence/presence_sheet.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/qr_profile_popup.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/team_badge.dart';

/// Opens the sheet. Pages are opened from [context], after the sheet left.
Future<void> showPeopleSheet(BuildContext context) async {
  AzamanHaptics.selection();
  final open = await AzamanSheet.showPanel<void Function(BuildContext)>(
    context,
    builder: (sheet, scroll) => PeopleSheet(
      scroll: scroll,
      onOpen: (go) => Navigator.of(sheet).pop(go),
    ),
  );
  if (open != null && context.mounted) open(context);
}

class PeopleSheet extends ConsumerStatefulWidget {
  const PeopleSheet({super.key, this.scroll, required this.onOpen});

  final ScrollController? scroll;

  /// Leaves the sheet and does this on the page under it.
  final ValueChanged<void Function(BuildContext)> onOpen;

  @override
  ConsumerState<PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends ConsumerState<PeopleSheet> {
  /// Requests whose answer is on its way, and what went wrong with others.
  final _answering = <String>{};
  final _wrong = <String, String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final people = ref.read(friendProvider);
      people.fetchPendingRequests();
      if (!people.friendsRead) people.fetchFriends();
    });
  }

  void _page(Widget page) => widget.onOpen((c) => _push(c, page));

  static Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _chat(InboxEntry e) {
    AzamanHaptics.selection();
    widget.onOpen((c) async {
      final people = ProviderScope.containerOf(c, listen: false);
      await _push(
        c,
        FriendChatScreen(
          friendshipId: e.id,
          friendUsername: e.title,
          friendId: e.friendId ?? 0,
        ),
      );
      if (!c.mounted) return;
      people.read(friendProvider)
        ..fetchFriends()
        ..fetchUnreadCount();
    });
  }

  Future<void> _answer(String id, {required bool accept}) async {
    if (id.isEmpty || _answering.contains(id)) return;
    AzamanHaptics.selection();
    setState(() {
      _answering.add(id);
      _wrong.remove(id);
    });
    try {
      await ref.read(friendProvider).answerRequest(id, accept: accept);
      if (accept) AzamanHaptics.confirm();
    } catch (e) {
      if (mounted) setState(() => _wrong[id] = plainError(e));
    } finally {
      if (mounted) setState(() => _answering.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final provider = ref.watch(friendProvider);
    final username = ref.watch(
      authProvider.select((a) => a.user?.username ?? ''),
    );
    final nearby =
        AppConfig.presenceApiEnabled && ref.watch(presenceVisibleProvider);
    final asking = provider.pendingRequests;
    final people =
        [
          for (final f in provider.friends)
            InboxEntry.fromFriend(f, currentUsername: username),
        ]..sort((a, b) {
          if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });

    Widget way(String key, IconData icon, String label, VoidCallback onTap) =>
        Expanded(
          child: Semantics(
            button: true,
            label: label,
            excludeSemantics: true,
            onTap: onTap,
            child: ScaleTap(
              key: ValueKey('people-$key'),
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 78),
                padding: const EdgeInsets.symmetric(
                  horizontal: 3,
                  vertical: 10,
                ),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: ShapeDecoration(
                  color: colors.softSurface,
                  shape: azSquircle(78),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 22, color: colors.accent),
                    const SizedBox(height: 7),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    Widget heading(String text, {Widget? trailing}) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  text,
                  style: AzText.label.copyWith(
                    color: colors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );

    final again = TextButton(
      onPressed: () {
        provider
          ..fetchFriends()
          ..fetchPendingRequests();
      },
      child: Text(
        'Try again',
        style: AzText.button.copyWith(color: colors.accent),
      ),
    );

    return CustomScrollView(
      key: const ValueKey('people-sheet'),
      controller: widget.scroll,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                  child: Semantics(
                    header: true,
                    child: Text(
                      'People',
                      style: AzText.titleXl.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Row(
                  children: [
                    way(
                      'find',
                      HugeIconsStroke.userSearch01,
                      'Find',
                      () => _page(const ContactsScreen()),
                    ),
                    if (username.isNotEmpty)
                      way(
                        'code',
                        HugeIconsStroke.qrCode,
                        'My code',
                        () => widget.onOpen(
                          (c) => showQrProfilePopup(c, username),
                        ),
                      ),
                    way(
                      'scan',
                      HugeIconsStroke.camera01,
                      'Scan',
                      () => _page(const QrScannerScreen()),
                    ),
                    if (nearby)
                      way(
                        'nearby',
                        HugeIconsStroke.radar03,
                        'Nearby',
                        () => widget.onOpen(showPresenceSheet),
                      ),
                  ],
                ),
              ),
              if (asking.isNotEmpty) heading('Asking to connect'),
              if (asking.isNotEmpty)
                SliverList.builder(
                  itemCount: asking.length,
                  itemBuilder: (_, i) {
                    final id = FriendProvider.requestIdOf(asking[i]);
                    return _Asking(
                      key: ValueKey('people-asking-$id'),
                      request: asking[i],
                      colors: colors,
                      busy: _answering.contains(id),
                      wrong: _wrong[id],
                      onAnswer: (accept) => _answer(id, accept: accept),
                    );
                  },
                ),
              if (provider.pendingRequestsFailed && asking.isEmpty)
                heading('Requests could not be read', trailing: again),
              heading(
                'Your people',
                trailing: TextButton.icon(
                  key: const ValueKey('people-new-group'),
                  onPressed: () => _page(const GroupCreateScreen()),
                  icon: Icon(
                    HugeIconsStroke.userGroup,
                    size: 17,
                    color: colors.accent,
                  ),
                  label: Text(
                    'New group',
                    style: AzText.button.copyWith(color: colors.accent),
                  ),
                ),
              ),
              if (people.isNotEmpty)
                SliverList.builder(
                  itemCount: people.length,
                  itemBuilder: (_, i) => _Person(
                    key: ValueKey('people-friend-${people[i].id}'),
                    entry: people[i],
                    colors: colors,
                    onTap: () => _chat(people[i]),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 24),
                    child: provider.friendsFailed
                        ? Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Your people could not be read.',
                                  style: AzText.body.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                              again,
                            ],
                          )
                        : Text(
                            provider.friendsRead
                                ? 'Nobody yet. Find somebody, or let them '
                                      'scan your code.'
                                : 'Reading your people…',
                            style: AzText.body.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Asking extends StatelessWidget {
  const _Asking({
    super.key,
    required this.request,
    required this.colors,
    required this.busy,
    required this.onAnswer,
    this.wrong,
  });

  final Map<String, dynamic> request;
  final AzamanColors colors;
  final bool busy;
  final String? wrong;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final raw = request['requester'] ?? request['sender'];
    final who = raw is Map ? raw : const {};
    final shown = PersonName.of(who) ?? PersonName.of(request) ?? 'Somebody';
    final said = '${request['message'] ?? ''}'.trim();
    Widget answer(String word, bool accept) => Semantics(
      button: true,
      enabled: !busy,
      label: '$word $shown',
      excludeSemantics: true,
      onTap: busy ? null : () => onAnswer(accept),
      child: ScaleTap(
        onTap: busy ? null : () => onAnswer(accept),
        child: Container(
          height: 44,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: ShapeDecoration(
            color: accept ? colors.accent : colors.surface,
            shape: activitySquircle(24),
          ),
          child: Text(
            word,
            style: AzText.button.copyWith(
              color: accept ? colors.onAccent : colors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: ShapeDecoration(
          color: colors.softSurface,
          shape: activitySquircle(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                NameFace(name: shown, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NameWithTeamBadge(
                        badge: TeamBadge.parse(who['teamBadge']),
                        ink: colors.textPrimary,
                        paper: colors.softSurface,
                        name: Text(
                          shown,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.bodyL.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (said.isNotEmpty)
                        Text(
                          said,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.body.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            AnimatedOpacity(
              opacity: busy ? 0.5 : 1,
              duration: const Duration(milliseconds: 120),
              child: Row(
                children: [
                  Expanded(child: answer('Accept', true)),
                  const SizedBox(width: 8),
                  Expanded(child: answer('Not now', false)),
                ],
              ),
            ),
            if (wrong != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(
                  wrong!,
                  style: AzText.body.copyWith(color: colors.danger),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person({
    super.key,
    required this.entry,
    required this.colors,
    required this.onTap,
  });

  final InboxEntry entry;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${entry.title}${entry.isOnline ? ', online' : ''}. Open the chat',
    excludeSemantics: true,
    onTap: onTap,
    child: ScaleTap(
      onTap: onTap,
      child: ColoredBox(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
          child: Row(
            children: [
              ChatAvatar(
                imageUrl: entry.avatarUrl,
                name: entry.title,
                size: 44,
                cornerRadius: 14,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NameWithTeamBadge(
                      badge: entry.badge,
                      ink: colors.textPrimary,
                      paper: colors.surface,
                      name: Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyL.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (entry.isOnline)
                      Text(
                        'Online',
                        style: AzText.body.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                HugeIconsStroke.message01,
                size: 20,
                color: colors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
