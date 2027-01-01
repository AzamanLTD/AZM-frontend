/// Circular member portraits overlap behind the group photo. A quiet group
/// uses a pair of active members without implying that they have spoken.
library;

import 'package:flutter/material.dart';

import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';

class GroupIdentityAvatar extends StatelessWidget {
  final GroupSummary group;
  final InboxTone tone;

  /// The outer box; each portrait is [tileFactor] of it.
  final double size;

  const GroupIdentityAvatar({
    super.key,
    required this.group,
    required this.tone,
    this.size = 56,
  });

  static const double tileFactor = 0.62;

  /// The cut-out between the two tiles, in the row's background colour.
  static const double gap = 2;

  /// Where the back tile's initial sits: in the corner the front tile
  /// leaves uncovered.
  static const Alignment backInitialAlignment = Alignment(0.6, -0.6);

  @override
  Widget build(BuildContext context) {
    final speakers = _recent();
    if (speakers.isNotEmpty) return _cluster(speakers);
    final tile = size * tileFactor;
    final faces = _faces();
    final front = faces.isNotEmpty
        ? faces.first
        : _Face(name: group.name, url: null);
    final back = faces.length > 1
        ? faces[1]
        : _Face(name: group.name, url: null);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            right: 0,
            child: KeyedSubtree(
              key: const ValueKey('group_avatar_back'),
              child: back.url == null || back.url!.isEmpty
                  ? _initialTile(back, tile)
                  : _portrait(back, tile),
            ),
          ),
          Positioned(
            left: 0,
            bottom: 0,
            child: Container(
              key: const ValueKey('group_avatar_gap'),
              padding: const EdgeInsets.all(gap),
              decoration: BoxDecoration(
                color: tone.lowerFill,
                shape: BoxShape.circle,
              ),
              child: KeyedSubtree(
                key: const ValueKey('group_avatar_front'),
                child: _portrait(front, tile),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<GroupMember> _recent() {
    if (group.recentSenderIds.isEmpty) return const [];
    final wanted = group.recentSenderIds.toSet().take(3);
    final people = <int, GroupMember>{};
    for (final person in group.members) {
      if (person.removedAt == null && wanted.contains(person.userId)) {
        people[person.userId] = person;
      }
    }
    return [
      for (final id in wanted)
        if (people[id] case final member?) member,
    ];
  }

  Widget _cluster(List<GroupMember> speakers) {
    Widget tile(String key, double x, double y, double width, _Face face) =>
        Positioned(
          key: ValueKey(key),
          left: size * x,
          top: size * y,
          width: size * width,
          height: size * width,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tone.lowerFill,
            ),
            child: Padding(
              padding: EdgeInsets.all(size * .023),
              child: _portrait(face, size * (width - .046)),
            ),
          ),
        );
    final places = switch (speakers.length) {
      1 => const [(.61, .0)],
      2 => const [(.07, .035), (.55, .035)],
      _ => const [(.31, .0), (.0, .21), (.62, .21)],
    };
    return Semantics(
      label: 'Group, ${group.name}',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            for (final (i, member) in speakers.indexed)
              tile(
                'group_writer_${member.userId}',
                places[i].$1,
                places[i].$2,
                .38,
                _Face(
                  name: member.name ?? '?',
                  url: member.profilePictureUrl?.trim(),
                ),
              ),
            tile(
              'group_cluster_photo',
              .18,
              .36,
              .64,
              _Face(name: group.name, url: group.avatarUrl?.trim()),
            ),
          ],
        ),
      ),
    );
  }

  /// The group photo first, then active members, each only when real.
  List<_Face> _faces() {
    final out = <_Face>[];
    final url = group.avatarUrl?.trim();
    if (url != null && url.isNotEmpty) {
      out.add(_Face(name: group.name, url: url));
    }
    for (final m in group.members) {
      if (m.removedAt != null) continue;
      out.add(_Face(name: m.name ?? '', url: m.profilePictureUrl?.trim()));
      if (out.length == 2) break;
    }
    return out;
  }

  Widget _portrait(_Face f, double d) => ChatAvatar(
    imageUrl: f.url,
    name: f.name.isEmpty ? group.name : f.name,
    size: d,
    circular: true,
    fallbackFill: tone.muted,
    fallbackInk: tone.mutedInk,
  );

  /// The back tile without a photo: the member's initial, placed where the
  /// front tile does not cover it.
  Widget _initialTile(_Face f, double d) {
    final name = f.name.isEmpty ? group.name : f.name;
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';
    return Container(
      width: d,
      height: d,
      alignment: backInitialAlignment,
      decoration: BoxDecoration(color: tone.muted, shape: BoxShape.circle),
      child: Text(
        initial,
        key: const ValueKey('group_avatar_back_initial'),
        style: TextStyle(
          color: tone.mutedInk,
          fontWeight: FontWeight.w600,
          fontSize: d * 0.34,
          height: 1,
        ),
      ),
    );
  }
}

class _Face {
  const _Face({required this.name, required this.url});
  final String name;
  final String? url;
}
