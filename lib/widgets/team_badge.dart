// The badge beside the name of someone from the Azaman team.
//
// It comes only from the server's `teamBadge` (`senderTeamBadge` on a live
// message) and never from the text of a name, so a name that says "Admin"
// shows nothing. A missing or unknown value shows nothing either: an older
// server sends none. It tells people who they are talking to and decides
// nothing about what anyone may do.
//
// A group's own admin is something else: [GroupAdminMark] says "Group admin"
// in plain text, so nobody takes one for the other.
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

enum TeamBadge {
  admin('Admin', 'Azaman admin', HugeIconsSolid.shieldUser),
  dev('Dev', 'Azaman developer', HugeIconsSolid.sourceCode);

  const TeamBadge(this.label, this.spoken, this.icon);

  /// The word on the pill.
  final String label;

  /// What a screen reader says.
  final String spoken;
  final IconData icon;

  /// The server's value, or null for anything this app does not know.
  static TeamBadge? parse(Object? raw) => switch (raw) {
    'ADMIN' => admin,
    'DEV' => dev,
    _ => null,
  };
}

/// The pill. [ink] is the text colour of the surface it sits on and [paper]
/// that surface's own colour, so it reads as well as the name beside it on
/// either tone and in both modes. Admin is solid; Dev is the softer step.
class TeamBadgePill extends StatelessWidget {
  const TeamBadgePill(
    this.badge, {
    super.key,
    required this.ink,
    required this.paper,
  });

  final TeamBadge badge;
  final Color ink;
  final Color paper;

  @override
  Widget build(BuildContext context) {
    final solid = badge == TeamBadge.admin;
    final onPill = solid ? paper : ink;
    // It grows with the member's text size, but leaves room for the name.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    return Semantics(
      label: badge.spoken,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: solid
              ? ink
              : Color.alphaBlend(ink.withValues(alpha: 0.12), paper),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(badge.icon, size: scaler.scale(11), color: onPill),
              const SizedBox(width: 3),
              Text(
                badge.label,
                maxLines: 1,
                softWrap: false,
                textScaler: scaler,
                style: TextStyle(
                  color: onPill,
                  fontSize: 11,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A name with its badge on one line. A long name is cut short; the badge
/// never is. Without a badge this is the name alone, laid out as before.
class NameWithTeamBadge extends StatelessWidget {
  const NameWithTeamBadge({
    super.key,
    required this.name,
    required this.badge,
    required this.ink,
    required this.paper,
  });

  final Widget name;
  final TeamBadge? badge;
  final Color ink;
  final Color paper;

  @override
  Widget build(BuildContext context) {
    final badge = this.badge;
    if (badge == null) return name;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: DefaultTextStyle.merge(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: name,
          ),
        ),
        const SizedBox(width: 6),
        TeamBadgePill(badge, ink: ink, paper: paper),
      ],
    );
  }
}

/// Someone who runs a group or a Susu circle, which any member can be. Plain
/// words, never a pill or a shield: that is the Azaman team's badge.
class GroupAdminMark extends StatelessWidget {
  const GroupAdminMark({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    'Group admin',
    maxLines: 1,
    softWrap: false,
    style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
  );
}
