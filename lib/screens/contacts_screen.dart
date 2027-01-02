import 'package:flutter/foundation.dart';
import 'package:azaman/config.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:share_plus/share_plus.dart';
import '../azaman_id/azaman_id_config.dart';
import '../providers/auth_provider.dart';
import '../providers/friend_provider.dart';
import '../providers/theme_provider.dart';
import '../router/route_registry.dart';
import '../services/contact_service.dart';
import '../widgets/inbox/search_friendship.dart';
import '../widgets/nav_transitions.dart';
import '../widgets/story_ring.dart';
import '../widgets/team_badge.dart';
import 'friends/friend_chat_screen.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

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

Future<void> _pushVerifyNumber(BuildContext context) =>
    context.push<void>(AzRoutes.verifyPhone);

enum _Lookup { picked, typed, all }

/// No device numbers are sent until the person asks. Checking the entire
/// list requires a separate confirmation each time, even after OS permission.
class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({
    super.key,
    this.service,
    this.openChat = _pushFriendChat,
    this.verifyNumber = _pushVerifyNumber,
  });

  /// Test seams: the app uses the shared service and the real chat screen.
  final ContactService? service;
  final OpenFriendChat openChat;
  final Future<void> Function(BuildContext context) verifyNumber;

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
  _Lookup _last = _Lookup.picked;

  /// Whether others can find the user by number; null until the server says.
  bool? _ownNumberVerified;

  @override
  void initState() {
    super.initState();
    _loadRecent();
    _loadOwnNumber();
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

  Future<void> _loadOwnNumber() async {
    bool? verified;
    try {
      verified = await _service.ownNumberVerified();
    } catch (_) {
      // Unknown: the screen then says nothing about it.
    }
    if (!mounted) return;
    setState(() => _ownNumberVerified = verified);
  }

  Future<void> _verifyOwnNumber() async {
    await widget.verifyNumber(context);
    if (mounted) await _loadOwnNumber();
  }

  Future<void> _check(_Lookup mode) async {
    if (_checking) return;
    FocusScope.of(context).unfocus();
    final all = mode == _Lookup.all;
    final account = all ? ref.read(authProvider).user?.id : null;
    bool current() =>
        mounted && (!all || ref.read(authProvider).user?.id == account);
    if (all) {
      final confirmed = await AzamanSheet.showWhisper<bool>(
        context,
        builder: (sheet) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Find contacts on Azaman?',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              const Text(
                'This one-time check sends all phone numbers you allow to Azaman. Names and emails stay on your phone. Only people who allow discovery can appear.',
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('contacts-confirm-all'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => Navigator.pop(sheet, true),
                child: const Text('Check numbers once'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheet),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      );
      if (!current() || confirmed != true || _checking) return;
    }
    setState(() {
      if (all) _typing = false;
      _last = mode;
      _checking = true;
      _result = null;
      _matched = [];
    });
    final submitted = _number.text;
    final result = await switch (mode) {
      _Lookup.typed => _service.discoverTypedNumber(submitted),
      _Lookup.picked => _service.discoverExistingMembers(),
      _Lookup.all => _service.discoverAddressBook(stillWanted: current),
    };
    if (!mounted) return;
    setState(() {
      _checking = false;
      // An earlier lookup must never offer a chat for the number now visible.
      if (!current() || (mode == _Lookup.typed && submitted != _number.text)) {
        return;
      }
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
    ScaffoldMessenger.of(context).showSnackBar(azMessage(text));
  }

  Future<void> _invite() async {
    var link = await _service.getInviteLink();
    if (!mounted) return;
    if (link.isEmpty) {
      // Nobody without a handle has an invite code; everybody has a number.
      final number = normalizeAzamanNumber(
        ref.read(authProvider).user?.azamanId,
      );
      if (number != null) link = azamanIdShareLink(number);
    }
    if (link.isEmpty) {
      _say('Could not get your invite link. Try again.');
      return;
    }
    final box = context.findRenderObject();
    await SharePlus.instance.share(
      ShareParams(
        text: 'Join me on Azaman: $link',
        sharePositionOrigin: box is RenderBox && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      ),
    );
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
                  // The action takes much of this row, so the badge drops
                  // under a longer name instead of cutting it.
                  title: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        m.displayName,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (m.badge case final badge?)
                        TeamBadgePill(
                          badge,
                          ink: colors.textPrimary,
                          paper: colors.surface,
                        ),
                    ],
                  ),
                  subtitle: _savedName(m, colors),
                  // Large text wraps here instead of pushing the name out.
                  trailing: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                    ),
                    child: _personAction(m, colors),
                  ),
                );
              }, childCount: _matched.length),
            ),
            if (_ownNumberVerified == false)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                sliver: SliverToBoxAdapter(child: _ownNumberCard(colors)),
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
                label:
                    '${open == null ? c.username : 'Chat with ${c.username}'}'
                    '${c.badge == null ? '' : ', ${c.badge!.spoken}'}',
                onTap: open,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: open,
                  child: Column(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          StoryRing(
                            avatarUrl: c.profilePictureUrl,
                            counts: const StoryRingCounts.empty(),
                            isBoosted: false,
                            size: 56,
                          ),
                          // The name below has 56 to itself; the badge sits
                          // on the picture's lower edge.
                          if (c.badge case final badge?)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: -4,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: TeamBadgePill(
                                  badge,
                                  ink: colors.textPrimary,
                                  paper: colors.surface,
                                ),
                              ),
                            ),
                        ],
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

  /// The name this phone has for the person who was picked, so the user can
  /// tell that this is who they meant. It is never sent to Azaman.
  Widget? _savedName(MatchedContact m, AzamanColors colors) {
    final saved = _result?.savedName;
    if (saved == null || saved.toLowerCase() == m.displayName.toLowerCase()) {
      return null;
    }
    return Text(
      'Saved on your phone as $saved',
      style: TextStyle(color: colors.textSecondary, fontSize: 13),
    );
  }

  /// Finding works both ways only when the user's own number is verified, and
  /// sign-up lets them leave that for later. This is where they come back.
  Widget _ownNumberCard(AzamanColors colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'People cannot find you by number yet',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Verify your number so people who have it can find you on Azaman. '
            'You can turn that off in your Azaman ID.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          TextButton(
            key: const Key('contacts-verify-own'),
            onPressed: _verifyOwnNumber,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: EdgeInsets.zero,
            ),
            child: Text(
              'Verify my number',
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// What this person can be offered, decided by the friendship the server
  /// reported: chat only for an accepted friend, a request for anyone else.
  Widget? _personAction(MatchedContact m, AzamanColors colors) {
    if (_acting.contains(m.azamanId)) {
      return AzTurning(color: colors.accent);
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

  /// Keep single-contact and manual lookup available without full access.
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
            'Check phone numbers to find people who allow discovery. Names and emails stay on your phone.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          if (!kIsWeb &&
              !AppConfig.demoMode &&
              (defaultTargetPlatform == TargetPlatform.android ||
                  defaultTargetPlatform == TargetPlatform.iOS))
            FilledButton(
              key: const Key('contacts-all'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _checking ? null : () => _check(_Lookup.all),
              child: Text(
                _checking && _last == _Lookup.all
                    ? 'Checking…'
                    : 'Find all contacts',
              ),
            ),
          TextButton(
            key: const Key('contacts-choose'),
            onPressed: _checking ? null : () => _check(_Lookup.picked),
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(
              _checking && _last == _Lookup.picked
                  ? 'Checking…'
                  : 'Choose a contact',
            ),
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
                    onChanged: (_) {
                      if (_result == null) return;
                      setState(() {
                        _result = null;
                        _matched = [];
                      });
                    },
                    onSubmitted: (_) => _check(_Lookup.typed),
                    style: TextStyle(color: colors.textPrimary),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colors.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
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
                  onPressed: _checking ? null : () => _check(_Lookup.typed),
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
        _last == _Lookup.all
            ? 'No phone numbers were available to check.'
            : _last == _Lookup.typed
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
            : _last == _Lookup.all
            ? 'No matching contacts were found. Some people turn off discovery.'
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
              onPressed: _checking ? null : () => _check(_last),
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
