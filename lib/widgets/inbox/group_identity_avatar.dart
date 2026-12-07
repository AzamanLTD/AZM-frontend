/// Group identity avatar for the chat list: two overlapping squircles.
///
/// The FRONT squircle (bottom-left) is the group's own photo when it has
/// one, otherwise its first active member; the BACK squircle (top-right) is
/// the next face. A missing front photo falls back to calm initials; the
/// back tile, mostly covered, shows a photo or a plain muted squircle (never
/// a half-hidden letter, never an invented member).
///
/// The front squircle is cut out of the back one by a gap in the ground
/// colour, so the pair reads as two clean tiles. When the group runs a Susu
/// the gap becomes a thin ring (accent while a cycle is active, muted while
/// it is being set up): the one place a ring carries meaning.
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

  static const double tileFactor = 0.70;

  /// The squircle corner radius relative to the tile (16dp on a 56dp row
  /// avatar, the same proportion the single avatars use).
  static const double radiusFactor = 0.29;

  @override
  Widget build(BuildContext context) {
    final tile = size * tileFactor;
    final faces = _faces();
    final front = faces.isNotEmpty
        ? faces.first
        : _Face(name: group.name, url: null);
    final back = faces.length > 1 ? faces[1] : null;

    const gap = 2.5;
    final ringColor = !group.isSusuEnabled
        ? tone.lowerFill
        : (group.isSusuActive ? tone.badgeFill : tone.mutedInk);
    final ringKey = !group.isSusuEnabled
        ? null
        : ValueKey(
            group.isSusuActive
                ? 'group_susu_ring_active'
                : 'group_susu_ring_configuring',
          );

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
              // The back tile is mostly covered, so it never carries a
              // half-hidden initial: a photo when there is one, otherwise
              // a plain muted tile.
              child: back?.url == null || back!.url!.isEmpty
                  ? _blank(tile)
                  : _squircle(back, tile),
            ),
          ),
          Positioned(
            left: 0,
            bottom: 0,
            child: Container(
              key: ringKey,
              padding: const EdgeInsets.all(gap),
              decoration: BoxDecoration(
                color: tone.lowerFill,
                borderRadius: BorderRadius.circular(
                  (tile + gap * 2) * radiusFactor,
                ),
                border: group.isSusuEnabled
                    ? Border.all(color: ringColor, width: 1.5)
                    : null,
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

  Widget _blank(double d) => Container(
    width: d,
    height: d,
    decoration: BoxDecoration(
      color: tone.muted,
      borderRadius: BorderRadius.circular(d * radiusFactor),
    ),
  );
}

class _Face {
  const _Face({required this.name, required this.url});
  final String name;
  final String? url;
}
