import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/close_friends_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/load_failed_state.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Every friend with a tick: ticked ones see the stories kept for close
/// friends. Nobody is told that they are on the list or off it.
class CloseFriendsScreen extends ConsumerStatefulWidget {
  const CloseFriendsScreen({super.key});

  @override
  ConsumerState<CloseFriendsScreen> createState() => _CloseFriendsScreenState();
}

class _CloseFriendsScreenState extends ConsumerState<CloseFriendsScreen> {
  final _search = TextEditingController();

  /// Who was ticked when the page opened. They stand first, and nobody moves
  /// under the finger when a tick changes.
  Set<int>? _first;

  /// Rows the server is being asked about.
  final _asking = <int>{};
  final _notSaved = <int>{};

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _change(int id, bool on) async {
    if (!_asking.add(id)) return;
    AzamanHaptics.selection();
    setState(() => _notSaved.remove(id));
    final saved = await ref
        .read(closeFriendsProvider.notifier)
        .change(id, on: on);
    if (!mounted) return;
    setState(() {
      _asking.remove(id);
      if (!saved) _notSaved.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final close = ref.watch(closeFriendsProvider);
    final friends = ref.watch(friendsToChooseProvider);
    final count = close.valueOrNull?.ids.length;

    return AzTwoTonePage(
      title: 'Close friends',
      doodles: DoodlePage.chat,
      upper: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${switch (count) {
                null => '',
                0 => 'Nobody yet. ',
                1 => '1 person. ',
                final n => '$n people. ',
              }}Only they see the stories you keep for close friends. '
              'They are not told.',
              style: TextStyle(
                color: tone.upper.textSecondary,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: 'Find a friend',
                hintStyle: TextStyle(color: tone.upper.textSecondary),
                prefixIcon: Icon(
                  HugeIconsStroke.search01,
                  color: tone.upper.textSecondary,
                  size: 20,
                ),
                filled: true,
                fillColor: tone.chipFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
              style: TextStyle(color: tone.upper.textPrimary),
            ),
          ],
        ),
      ),
      body: switch ((close, friends)) {
        (AsyncValue(value: final list?), AsyncValue(value: final people?)) =>
          _people(tone.page, list.ids, people),
        (AsyncError(:final error), _) ||
        (_, AsyncError(:final error)) => LoadFailedState(
          title: "Couldn't load your friends",
          message: plainError(error),
          onRetry: () {
            ref.invalidate(friendsToChooseProvider);
            ref.read(closeFriendsProvider.notifier).load();
          },
        ),
        _ => const AzLoadingRows(),
      },
    );
  }

  Widget _people(
    AzamanColors colors,
    Set<int> close,
    List<Map<String, dynamic>> friends,
  ) {
    final first = _first ??= {...close};
    int idOf(Map<String, dynamic> f) => (f['id'] as num).toInt();
    final wanted = _search.text.trim().toLowerCase();
    final all = [
      ...friends.where((f) => first.contains(idOf(f))),
      ...friends.where((f) => !first.contains(idOf(f))),
    ];
    final shown = wanted.isEmpty
        ? all
        : [
            for (final f in all)
              if ('${f['displayName'] ?? ''} ${f['username'] ?? ''}'
                  .toLowerCase()
                  .contains(wanted))
                f,
          ];
    if (shown.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            friends.isEmpty
                ? 'You have no friends here yet. Add some, then choose the '
                      'close ones.'
                : 'No friend by that name.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 15),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        8,
        8,
        8,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: shown.length,
      itemBuilder: (_, i) {
        final friend = shown[i];
        final id = idOf(friend);
        return _FriendRow(
          key: ValueKey('close-$id'),
          name: PersonName.of(friend) ?? 'Azaman member',
          avatarUrl: friend['profilePictureUrl']?.toString(),
          badge: TeamBadge.parse(friend['teamBadge']),
          colors: colors,
          on: close.contains(id),
          asking: _asking.contains(id),
          notSaved: _notSaved.contains(id),
          onChanged: (on) => _change(id, on),
        );
      },
    );
  }
}

class _FriendRow extends StatelessWidget {
  const _FriendRow({
    super.key,
    required this.name,
    required this.avatarUrl,
    required this.badge,
    required this.colors,
    required this.on,
    required this.asking,
    required this.notSaved,
    required this.onChanged,
  });

  final String name;
  final String? avatarUrl;
  final TeamBadge? badge;
  final AzamanColors colors;
  final bool on;
  final bool asking;
  final bool notSaved;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      checked: on,
      enabled: !asking,
      child: ListTile(
        minTileHeight: 60,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: ExcludeSemantics(
          child: AzAvatar(imageUrl: avatarUrl, name: name),
        ),
        title: NameWithTeamBadge(
          badge: badge,
          ink: colors.textPrimary,
          paper: colors.background,
          name: Text(
            name,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        subtitle: notSaved
            ? Semantics(
                liveRegion: true,
                child: Text(
                  on
                      ? 'Not saved. Still on the list.'
                      : 'Not saved. Try again.',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            : null,
        trailing: SizedBox.square(
          dimension: 26,
          child: asking
              ? AzTurning(size: 22, color: colors.textPrimary, label: 'Saving')
              : Icon(
                  on
                      ? HugeIconsSolid.checkmarkCircle02
                      : HugeIconsStroke.circle,
                  size: 26,
                  color: on ? colors.textPrimary : colors.textSecondary,
                ),
        ),
        onTap: asking ? null : () => onChanged(!on),
      ),
    ),
  );
}
