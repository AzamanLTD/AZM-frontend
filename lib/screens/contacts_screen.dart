import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:share_plus/share_plus.dart';
import '../providers/friend_provider.dart';
import '../providers/theme_provider.dart';
import '../services/contact_service.dart';
import '../widgets/inbox/search_friendship.dart';
import '../widgets/nav_transitions.dart';
import '../widgets/story_ring.dart';
import 'friends/friend_chat_screen.dart';

/// Opens an accepted friend's existing chat.
typedef OpenFriendChat =
    void Function(
      BuildContext context, {
      required String friendshipId,
      required String username,
      required int friendId,
    });

void _pushFriendChat(
  BuildContext context, {
  required String friendshipId,
  required String username,
  required int friendId,
}) {
  pushWithVerticalTransition(
    context,
    FriendChatScreen(
      friendshipId: friendshipId,
      friendUsername: username,
      friendId: friendId,
    ),
  );
}

/// Find one person at a time: choose a contact, or type a number. Nothing is
/// checked until the user does one of the two, and the address book is never
/// uploaded. Accepted friends open their chat; anyone else gets a request.
class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({
    super.key,
    this.service,
    this.openChat = _pushFriendChat,
  });

  /// Test seams: the app uses the shared service and the real chat screen.
  final ContactService? service;
  final OpenFriendChat openChat;

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  late final ContactService _service =
      widget.service ?? ContactService.instance;
  final TextEditingController _number = TextEditingController();

  List<RecentContact> _recent = [];
  List<MatchedContact> _matched = [];
  bool _checking = false;
  bool _typing = false;

  /// People with a request or an acceptance on its way to the server.
  final Set<String> _acting = {};

  /// The honest outcome of the last check. `null` means we never asked, or
  /// the user closed the picker. An empty match list is only one of several
  /// possible states, and the copy for each says which one actually happened.
  ContactDiscoveryResult? _result;
  bool _lastWasTyped = false;

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    final recent = await _service.getRecent();
    if (!mounted) return;
    setState(() => _recent = recent);
  }

  Future<void> _check({required bool typed}) async {
    if (_checking) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _checking = true;
      _result = null;
      _matched = [];
    });
    final result = typed
        ? await _service.discoverTypedNumber(_number.text)
        : await _service.discoverExistingMembers();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _lastWasTyped = typed;
      _result = result.cancelled ? null : result;
      _matched = result.matches;
    });
  }

  Future<void> _act(
    MatchedContact person,
    Future<FriendActionResult> Function(MatchedContact) action,
  ) async {
    if (!_acting.add(person.azamanId)) return;
    setState(() {});
    final result = await action(person);
    if (!mounted) return;
    final updated = result.person;
    setState(() {
      _acting.remove(person.azamanId);
      if (updated != null) {
        _matched = [
          for (final m in _matched)
            m.azamanId == updated.azamanId ? updated : m,
        ];
      }
    });
    if (updated == null) {
      _say(result.message ?? 'That did not go through.');
    } else if (updated.standing == SearchFriendship.friends) {
      // The inbox behind this screen gains the new friend.
      ref.read(friendProvider).fetchFriends();
      ref.read(friendProvider).fetchPendingRequests();
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _invite() async {
    final link = await _service.getInviteLink();
    if (!mounted) return;
    if (link.isEmpty) {
      _say('Could not get your invite link. Try again.');
      return;
    }
    await Share.share('Join me on Azaman: $link');
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              backgroundColor: Colors.transparent,
              pinned: false,
              floating: true,
              title: Text(
                'Contacts',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _invite,
                  child: Row(
                    children: [
                      Icon(
                        HugeIconsStroke.userAdd01,
                        color: colors.accent,
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Invite',
                        style: TextStyle(
                          color: colors.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_recent.isNotEmpty) _recentRail(colors),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              sliver: SliverToBoxAdapter(child: _findCard(colors)),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              sliver: SliverToBoxAdapter(child: _discoveryNote(colors)),
            ),
            if (_matched.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    'On Azaman',
                    style: TextStyle(
                      color: colors.textTertiary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            SliverList(
              delegate: SliverChildBuilderDelegate((_, i) {
                final m = _matched[i];
                return ListTile(
                  leading: StoryRing(
                    avatarUrl: m.avatar,
                    counts: const StoryRingCounts.empty(),
                    isBoosted: false,
                    size: 46,
                  ),
                  title: Text(
                    m.displayName,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: _personAction(m, colors),
                );
              }, childCount: _matched.length),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recentRail(AzamanColors colors) {
    return SliverToBoxAdapter(
      child: SizedBox(
        height: 92,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: _recent.length,
          itemBuilder: (_, i) {
            final c = _recent[i];
            final friendId = int.tryParse(c.userId);
            // Recent people are accepted friends, so their chat exists.
            final VoidCallback? open = friendId == null
                ? null
                : () => widget.openChat(
                    context,
                    friendshipId: c.friendshipId,
                    username: c.username,
                    friendId: friendId,
                  );
            return Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Semantics(
                button: open != null,
                label: open == null ? c.username : 'Chat with ${c.username}',
                onTap: open,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: open,
                  child: Column(
                    children: [
                      StoryRing(
                        avatarUrl: c.profilePictureUrl,
                        counts: const StoryRingCounts.empty(),
                        isBoosted: false,
                        size: 56,
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 56,
                        child: Text(
                          c.username,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// What this person can be offered, decided by the friendship the server
  /// reported: chat only for an accepted friend, a request for anyone else.
  Widget? _personAction(MatchedContact m, AzamanColors colors) {
    if (_acting.contains(m.azamanId)) {
      return SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(strokeWidth: 2, color: colors.accent),
      );
    }
    Widget note(String text) =>
        Text(text, style: TextStyle(color: colors.textTertiary, fontSize: 13));
    Widget button(String text, VoidCallback onPressed) => TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      child: Text(
        text,
        style: TextStyle(color: colors.accent, fontWeight: FontWeight.w700),
      ),
    );
    switch (m.standing) {
      case SearchFriendship.friends:
        if (!m.canChat) return note('Friends');
        return IconButton(
          tooltip: 'Chat with ${m.displayName}',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(HugeIconsStroke.bubbleChat, color: colors.accent),
          onPressed: () => widget.openChat(
            context,
            friendshipId: m.friendshipId!,
            username: m.username!,
            friendId: m.friendId!,
          ),
        );
      case SearchFriendship.requestSent:
        return note('Request sent');
      case SearchFriendship.requestedYou:
        if ((m.friendshipId ?? '').isEmpty) return note('Asked to be friends');
        return button('Accept', () => _act(m, _service.acceptRequest));
      case SearchFriendship.none:
        return button('Add friend', () => _act(m, _service.requestFriend));
      case SearchFriendship.unavailable:
        return null;
    }
  }

  /// Both ways to find someone, and what each one sends, said before either
  /// can be used.
  Widget _findCard(AzamanColors colors) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(HugeIconsStroke.userGroup, size: 18, color: colors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Find your people on Azaman',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Choose one contact or type a number. We send only that '
            "person's numbers, to check whether they are on Azaman. Your "
            'address book is never uploaded.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('contacts-choose'),
            onPressed: _checking ? null : () => _check(typed: false),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            child: Text(_checking ? 'Checking…' : 'Choose a contact'),
          ),
          const SizedBox(height: 4),
          if (!_typing)
            TextButton(
              key: const Key('contacts-type'),
              onPressed: _checking
                  ? null
                  : () => setState(() => _typing = true),
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: Text(
                'Type a number',
                style: TextStyle(color: colors.accent),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('contacts-number'),
                    controller: _number,
                    autofocus: true,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _check(typed: true),
                    style: TextStyle(color: colors.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Phone number',
                      hintText: '024 412 3456',
                      labelStyle: TextStyle(color: colors.textSecondary),
                      hintStyle: TextStyle(color: colors.textTertiary),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const Key('contacts-check'),
                  onPressed: _checking ? null : () => _check(typed: true),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: Text('Check', style: TextStyle(color: colors.accent)),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// One line that says what actually happened. Never a cheerful "no matches"
  /// when the request failed or the permission was declined.
  Widget _discoveryNote(AzamanColors colors) {
    final result = _result;
    if (result == null) return const SizedBox.shrink();
    final (String text, bool isError) = switch (result.status) {
      ContactDiscoveryStatus.permissionDenied => (
        'Contacts access is off. You can still type a number.',
        false,
      ),
      ContactDiscoveryStatus.noNumbers => (
        _lastWasTyped
            ? 'That does not look like a complete phone number.'
            : 'That contact has no phone number we can check.',
        false,
      ),
      ContactDiscoveryStatus.failed => (
        result.message ?? 'Contact discovery failed.',
        true,
      ),
      // Not found has more than one cause, and we do not say which: someone
      // may have chosen not to be found by their number.
      ContactDiscoveryStatus.ok => (
        result.hasMatches
            ? ''
            : 'We could not find that person on Azaman. They may not have '
                  'joined, or may not want to be found by number. You can '
                  'invite them.',
        false,
      ),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: isError ? colors.danger : colors.textTertiary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
          if (isError)
            TextButton(
              onPressed: _checking ? null : () => _check(typed: _lastWasTyped),
              child: Text(
                'Retry',
                style: TextStyle(color: colors.accent, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
