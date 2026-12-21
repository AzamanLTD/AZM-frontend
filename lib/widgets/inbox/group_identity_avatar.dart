/// Pictured groups use a three-portrait cluster with the active member count.
/// Smaller or unpictured groups keep the paired squircle layout below.
///
/// The FRONT squircle (bottom-left) is the group's own photo when it has
/// one, otherwise its first active member; the BACK squircle (top-right) is
/// the next face. Each shows its member's photo, or calm initials when there
/// is none. The back tile's initial sits in its uncovered top-right corner,
/// so it is never half hidden. With only one face, the back tile shows the
/// group's own initial.
///
/// The front squircle is cut out of the back one by a thin gap in the row's
/// background colour, so the pair reads as two clean tiles. There is no ring
/// or border on a group avatar: an active Susu is shown by the coins glyph
/// in the preview line instead.
library;

import 'package:flutter/material.dart';

import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';

class GroupIdentityAvatar extends StatelessWidget {
  final GroupSummary group;
  final InboxTone tone;

  /// The outer box; each squircle is [tileFactor] of it.
  final double size;

  const GroupIdentityAvatar({
    super.key,
    required this.group,
    required this.tone,
    this.size = 56,
  });

  static const double tileFactor = 0.62;

  /// The squircle corner radius relative to the tile (the same proportion
  /// the single avatars use).
  static const double radiusFactor = 0.29;

  /// The cut-out between the two tiles, in the row's background colour.
  static const double gap = 2;

  /// Where the back tile's initial sits: in the corner the front tile
  /// leaves uncovered.
  static const Alignment backInitialAlignment = Alignment(0.6, -0.6);

  @override
  Widget build(BuildContext context) {
    if (usesCluster(group)) return _cluster();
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
                  : _squircle(back, tile),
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
                borderRadius: BorderRadius.circular(
                  (tile + gap * 2) * radiusFactor,
                ),
              ),
              child: KeyedSubtree(
                key: const ValueKey('group_avatar_front'),
                child: _squircle(front, tile),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static bool usesCluster(GroupSummary group) {
    var active = 0;
    var pictured = group.avatarUrl?.trim().isNotEmpty ?? false;
    for (final member in group.members) {
      if (member.removedAt != null) continue;
      active++;
      pictured =
          pictured || (member.profilePictureUrl?.trim().isNotEmpty ?? false);
      if (active >= 3 && pictured) return true;
    }
    return false;
  }

  Widget _cluster() {
    final active = group.members.where((m) => m.removedAt == null).toList();
    final faces = <_Face>[
      if (group.avatarUrl?.trim().isNotEmpty ?? false)
        _Face(name: group.name, url: group.avatarUrl?.trim()),
      for (final pictured in [true, false])
        for (final m
            in active
                .where(
                  (member) =>
                      (member.profilePictureUrl?.trim().isNotEmpty ?? false) ==
                      pictured,
                )
                .take(3))
          _Face(
            name: m.username ?? group.name,
            url: m.profilePictureUrl?.trim(),
          ),
    ];
    Widget disc(double x, double y, Widget child) => Positioned(
      left: size * x,
      top: size * y,
      width: size * .48,
      height: size * .48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tone.lowerFill,
        ),
        child: Padding(padding: EdgeInsets.all(size * .024), child: child),
      ),
    );
    Widget photo(int i) => ChatAvatar(
      name: faces[i].name.isEmpty ? group.name : faces[i].name,
      imageUrl: faces[i].url,
      circular: true,
      size: size * .432,
      fallbackInk: tone.mutedInk,
      fallbackFill: tone.muted,
    );
    return Semantics(
      label: '${active.length} members',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            disc(.26, 0, photo(0)),
            disc(.025, .22, photo(1)),
            disc(.495, .22, photo(2)),
            disc(
              .26,
              .52,
              DecoratedBox(
                key: const ValueKey('group_cluster_count'),
                decoration: BoxDecoration(
                  color: tone.badgeFill,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      active.length > 99 ? '99+' : active.length.toString(),
                      style: TextStyle(
                        color: tone.badgeInk,
                        fontSize: size * .22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The group photo first, then active members, each only when real.
  List<_Face> _faces() {
    final out = <_Face>[];
    final url = group.avatarUrl;
    if (url != null && url.isNotEmpty) {
      out.add(_Face(name: group.name, url: url));
    }
    for (final m in group.members) {
      if (m.removedAt != null) continue;
      out.add(_Face(name: m.username ?? '', url: m.profilePictureUrl));
      if (out.length == 2) break;
    }
    return out;
  }

  Widget _squircle(_Face f, double d) => ChatAvatar(
    imageUrl: f.url,
    name: f.name.isEmpty ? group.name : f.name,
    size: d,
    cornerRadius: d * radiusFactor,
    fallbackFill: tone.muted,
    fallbackInk: tone.mutedInk,
  );

  /// The back tile without a photo: the member's initial, placed where the
  /// front tile does not cover it.
  Widget _initialTile(_Face f, double d) {
    final name = f.name.isEmpty ? group.name : f.name;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return Container(
      width: d,
      height: d,
      alignment: backInitialAlignment,
      decoration: BoxDecoration(
        color: tone.muted,
        borderRadius: BorderRadius.circular(d * radiusFactor),
      ),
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
