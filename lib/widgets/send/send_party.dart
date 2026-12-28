// =============================================================================
// AZAMAN — THE PARTY (Send, 2026-12-16)
//
// The other person in a payment, drawn once and the same way on every money
// screen: a squircle avatar, their name, their handle, and one quiet line of
// status. It replaces the three differently tinted chips that used to sit at
// the top of Send (recipient pill, friend chip, balance chip).
//
//   * a chosen person: squircle avatar (72), name, @handle or AZM ID, and a
//     plain-text state ("Friend" / "Not connected") in the ink colour, never a
//     coloured chip. Tap to change.
//   * no one yet: a dashed squircle with a plus and the words "Who?" (never a
//     grey silhouette). Tap to choose.
//
// Below it, [RecentPeopleRail] shows the people the member has sent to or
// knows, as faces, one tap to choose.
//
// Colours come from the money stage skin only (ink, muted ink, glass, the
// sender's danger colour for "Not connected"): no stray tints.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/az_icon_tap.dart';

/// A squircle avatar: the photo when there is one, else the initial on the
/// stage's glass. [size] is the side.
class AzSquircleAvatar extends StatelessWidget {
  const AzSquircleAvatar({
    super.key,
    required this.name,
    this.url,
    this.size = 72,
  });

  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context);
    final ink = skin?.ink ?? Theme.of(context).colorScheme.onSurface;
    final glass =
        skin?.glass ?? Theme.of(context).colorScheme.surfaceContainerHighest;
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(size * 0.5),
    );
    return Semantics(
      label: name,
      image: url != null,
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: ColoredBox(
            color: glass,
            child: url != null
                ? AzamanNetworkImage(imageUrl: url!, fit: BoxFit.cover)
                : Center(
                    child: Text(
                      initial,
                      style: TextStyle(
                        color: ink,
                        fontSize: size * 0.4,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The Party: who this money is going to.
class SendParty extends StatelessWidget {
  const SendParty({
    super.key,
    required this.recipient,
    required this.lookingUp,
    required this.onChoose,
    required this.onClear,
    required this.dangerColor,
    this.compact = false,
    this.starred = false,
    this.onToggleStar,
    this.requesting = false,
    this.emptyLabel = 'Who?',
    this.emptyCaption = 'Name, @username or AZM ID',
  });

  /// Whether the chosen person is a favourite, and the toggle. Null toggle
  /// hides the star (e.g. a person with no canonical handle).
  final bool starred;
  final VoidCallback? onToggleStar;
  final bool requesting;
  final String emptyLabel;
  final String emptyCaption;

  /// The theme's danger colour, for "Not connected" only.
  final Color dangerColor;

  final SendRecipient? recipient;
  final bool lookingUp;
  final VoidCallback onChoose;
  final VoidCallback onClear;

  /// Short screens use a 56 avatar.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context);
    final ink = skin?.ink ?? Theme.of(context).colorScheme.onSurface;
    final muted = skin?.inkMuted ?? ink.withValues(alpha: 0.6);
    final r = recipient;
    final size = compact ? 56.0 : 72.0;

    if (r == null) {
      return ScaleTap(
        key: const ValueKey('send-recipient-field'),
        onTap: onChoose,
        child: Semantics(
          button: true,
          label: requesting ? 'Choose who to request from' : 'Choose recipient',
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 120),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  painter: _DashedSquirclePainter(color: muted),
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Center(
                      child: Icon(
                        HugeIconsStroke.add01,
                        size: size * 0.36,
                        color: ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  lookingUp ? 'Finding recipient…' : emptyLabel,
                  style: AzStageType.pillTitle(ink).copyWith(fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  emptyCaption,
                  style: AzStageType.line(muted).copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final connected = r.canReceive;
    final statusColor = connected ? muted : dangerColor;
    return ScaleTap(
      key: const ValueKey('send-recipient-confirmed'),
      onTap: onChoose,
      child: Semantics(
        button: true,
        label: requesting
            ? 'Request from ${r.identityLine}. Change person.'
            : 'Recipient: ${r.identityLine}. Change recipient.',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AzSquircleAvatar(name: r.name, url: r.avatarUrl, size: size),
                  if (onToggleStar != null)
                    Positioned(
                      left: -10,
                      top: -10,
                      child: GestureDetector(
                        key: const ValueKey('send-recipient-star'),
                        onTap: onToggleStar,
                        behavior: HitTestBehavior.opaque,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Align(
                            alignment: Alignment.center,
                            child: Semantics(
                              button: true,
                              toggled: starred,
                              label: starred
                                  ? 'Remove from favourites'
                                  : 'Add to favourites',
                              excludeSemantics: true,
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: starred
                                      ? skin?.primaryFill
                                      : skin?.glass,
                                  border: Border.all(
                                    color: skin?.hairline ?? Colors.transparent,
                                    width: 0.6,
                                  ),
                                ),
                                child: Icon(
                                  starred
                                      ? HugeIconsSolid.starCircle
                                      : HugeIconsStroke.star,
                                  size: 12,
                                  color: starred ? skin?.onPrimary : ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    right: -10,
                    top: -10,
                    child: AzIconTap(
                      key: const ValueKey('send-recipient-clear'),
                      label: 'Choose someone else',
                      onTap: onClear,
                      // A 44dp target around the 22dp disc.
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Align(
                          alignment: Alignment.center,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: skin?.glass,
                              border: Border.all(
                                color: skin?.hairline ?? Colors.transparent,
                                width: 0.6,
                              ),
                            ),
                            child: Icon(
                              HugeIconsStroke.cancel01,
                              size: 12,
                              color: ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                r.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzStageType.pillTitle(ink).copyWith(fontSize: 18),
              ),
              const SizedBox(height: 2),
              // The REAL identity line: a handle, or the AZM ID when there is
              // no handle. Never a fabricated @handle.
              DefaultTextStyle.merge(
                style: AzStageType.line(muted).copyWith(fontSize: 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        r.identityLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Text('  ·  '),
                    Text(
                      connected ? 'Friend' : 'Not connected',
                      key: ValueKey(
                        connected
                            ? 'send-friend-chip'
                            : 'send-not-connected-chip',
                      ),
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: connected
                            ? FontWeight.w500
                            : FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Party for a split: up to four overlapping faces, a count, and the
/// share each person is asked for. Tap to change who is in.
class SplitParty extends StatelessWidget {
  const SplitParty({
    super.key,
    required this.people,
    required this.onChoose,
    required this.shareText,
    this.compact = false,
  });

  final List<SendRecipient> people;
  final VoidCallback onChoose;

  /// "GH₵ 12.00 each" once an amount exists, else null (never a zero).
  final String? shareText;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context);
    final ink = skin?.ink ?? Theme.of(context).colorScheme.onSurface;
    final muted = skin?.inkMuted ?? ink.withValues(alpha: 0.6);
    final size = compact ? 48.0 : 60.0;
    if (people.isEmpty) {
      return SendParty(
        recipient: null,
        lookingUp: false,
        onChoose: onChoose,
        onClear: () {},
        dangerColor: ink,
        compact: compact,
        emptyLabel: 'Who is in?',
        emptyCaption: 'Pick the friends splitting this with you',
      );
    }
    final shown = people.take(4).toList();
    final overlap = size * 0.28;
    return ScaleTap(
      key: const ValueKey('split-party'),
      onTap: onChoose,
      child: Semantics(
        button: true,
        label:
            'Splitting with ${people.length} '
            '${people.length == 1 ? 'person' : 'people'}. Change.',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: size,
                width: size + (shown.length - 1) * (size - overlap),
                child: Stack(
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      Positioned(
                        left: i * (size - overlap),
                        child: AzSquircleAvatar(
                          name: shown[i].name,
                          url: shown[i].avatarUrl,
                          size: size,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'You and ${people.length} ${people.length == 1 ? 'friend' : 'friends'}',
                style: AzStageType.pillTitle(ink).copyWith(fontSize: 18),
              ),
              const SizedBox(height: 2),
              Text(
                shareText ?? 'Equal shares',
                key: const ValueKey('split-share-line'),
                style: AzStageType.line(muted).copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// People as faces: one tap picks them. The first tile opens the full
/// recipient sheet (search by name, @username, AZM ID or phone).
class RecentPeopleRail extends StatelessWidget {
  const RecentPeopleRail({
    super.key,
    required this.people,
    this.requesting = false,
    required this.onPick,
    required this.onSearch,
    this.starred = const <String>{},
  });

  final bool requesting;
  final List<SendRecipient> people;
  final ValueChanged<SendRecipient> onPick;
  final VoidCallback onSearch;

  /// Lower-cased usernames of favourites: they wear a small star.
  final Set<String> starred;

  @override
  Widget build(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context);
    final ink = skin?.ink ?? Theme.of(context).colorScheme.onSurface;
    final muted = skin?.inkMuted ?? ink.withValues(alpha: 0.6);
    return SizedBox(
      key: const ValueKey('send-recent-rail'),
      // Reserve the avatar, gap and one complete line at the system scale.
      height: (64 + MediaQuery.textScalerOf(context).scale(12) * 1.30)
          .clamp(92.0, double.infinity)
          .toDouble(),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: people.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          if (i == 0) {
            return _RailTile(
              label: 'Search',
              onTap: onSearch,
              semantics: 'Search for a person',
              face: Container(
                width: 56,
                height: 56,
                decoration: ShapeDecoration(
                  color: skin?.glass,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                child: Icon(HugeIconsStroke.search01, size: 22, color: ink),
              ),
              muted: muted,
            );
          }
          final p = people[i - 1];
          final first = p.name.split(' ').first;
          return _RailTile(
            key: ValueKey('send-recent-${p.username ?? p.azamanId}'),
            label: first,
            onTap: () => onPick(p),
            semantics: requesting
                ? 'Request from ${p.name}'
                : 'Send to ${p.name}',
            face: Stack(
              clipBehavior: Clip.none,
              children: [
                AzSquircleAvatar(name: p.name, url: p.avatarUrl, size: 56),
                if (starred.contains((p.username ?? '').toLowerCase()))
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: skin?.primaryFill,
                      ),
                      child: Icon(
                        HugeIconsSolid.starCircle,
                        size: 11,
                        color: skin?.onPrimary,
                      ),
                    ),
                  ),
              ],
            ),
            muted: muted,
          );
        },
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  const _RailTile({
    super.key,
    required this.label,
    required this.onTap,
    required this.face,
    required this.semantics,
    required this.muted,
  });

  final String label;
  final VoidCallback onTap;
  final Widget face;
  final String semantics;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      child: Semantics(
        button: true,
        label: semantics,
        excludeSemantics: true,
        child: SizedBox(
          width: (MediaQuery.textScalerOf(context).scale(12) * 5)
              .clamp(64.0, 144.0)
              .toDouble(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              face,
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.label.copyWith(
                  color: muted,
                  fontSize: 12,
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

class _DashedSquirclePainter extends CustomPainter {
  _DashedSquirclePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(size.width * 0.5),
    );
    final path = shape.getOuterPath(Offset.zero & size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = color;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedSquirclePainter old) => old.color != color;
}
