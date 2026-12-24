// lib/widgets/home/recent_circles.dart
// =============================================================================
// AZAMAN — RECENT: PEOPLE & CIRCLES, COMING UP, FILTERS (owner, 8 Dec 2026)
//
// The Recent page is more than a list of rows. At the top:
//   * PEOPLE & CIRCLES — round bubbles in a neat zigzag: the people you
//     chatted with or paid most recently, your susu circles (a ring shows
//     how far the cycle has gone, a dot when your contribution is due) and
//     your group chats. They drift a few pixels when Recent opens, then
//     rest (a bounded run, never an endless loop; still with reduced
//     motion). Tap a person for Send, Request or Chat; a susu opens the
//     susu; a group opens its chat.
//   * COMING UP — small cards for what is due next: susu cycles and the
//     bills the server reports as outstanding. Nothing is invented.
//   * FILTER CHIPS — All, Sent, Received, Susu, Bills, Stores.
//
// Data comes only from providers that already exist (friends, groups, susu,
// bills). People are ordered as the server orders friendships: by the last
// message or transfer.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/scale_tap.dart';

// ── DATA ────────────────────────────────────────────────────────────────────

enum RecentCircleKind { person, susu, group }

@immutable
class RecentCircle {
  const RecentCircle({
    required this.kind,
    required this.id,
    required this.title,
    this.avatarUrl,
    this.friendId,
    this.progress,
    this.due = false,
  });

  final RecentCircleKind kind;

  /// friendshipId (person), susu id (susu) or group id (group).
  final String id;
  final String title;
  final String? avatarUrl;
  final int? friendId;

  /// How far a susu's cycle has gone (0..1); null when unknown — then no
  /// ring is drawn, never an empty one that reads as "nothing paid".
  final double? progress;

  /// A susu contribution is due within the next three days.
  final bool due;
}

/// At most this many bubbles: two neat rows on a phone.
const int kRecentCircleCap = 12;

final recentCirclesProvider = Provider<List<RecentCircle>>((ref) {
  final now = DateTime.now();

  final susus = <RecentCircle>[];
  // Launch edition: a feature that waits adds nothing here.
  final susuWaits = ref.watch(featureLockedProvider(LaunchFeature.susu));
  final mine = susuWaits
      ? const <SusuSummary>[]
      : ref.watch(susuListProvider).valueOrNull ?? const <SusuSummary>[];
  for (final s in mine) {
    if (s.status != SusuStatus.active) continue;
    final next = s.nextCycle;
    double? progress;
    if (next != null && s.totalCycles > 0) {
      progress = ((next.cycleNumber - 1) / s.totalCycles).clamp(0.0, 1.0);
    }
    final due =
        next != null &&
        !next.isMe &&
        next.scheduledRunAt.difference(now).inHours <= 72 &&
        !next.scheduledRunAt.isBefore(now.subtract(const Duration(days: 1)));
    susus.add(
      RecentCircle(
        kind: RecentCircleKind.susu,
        id: s.id,
        title: s.name,
        progress: progress,
        due: due,
      ),
    );
  }

  final people = <RecentCircle>[];
  final friends = ref.watch(friendProvider).friends;
  for (final f in friends) {
    final e = InboxEntry.fromFriend(f);
    if (e.id.isEmpty || e.lastAt == null) continue;
    people.add(
      RecentCircle(
        kind: RecentCircleKind.person,
        id: e.id,
        title: e.title,
        avatarUrl: e.avatarUrl,
        friendId: e.friendId,
      ),
    );
    if (people.length >= 8) break;
  }

  final groups = <RecentCircle>[];
  final gs = ref.watch(groupListProvider).valueOrNull ?? const <GroupSummary>[];
  for (final g in gs) {
    if (g.isSusuEnabled) continue; // shown as its susu
    groups.add(
      RecentCircle(
        kind: RecentCircleKind.group,
        id: g.id,
        title: g.name,
        avatarUrl: g.avatarUrl,
      ),
    );
    if (groups.length >= 3) break;
  }

  return [...susus, ...people, ...groups].take(kRecentCircleCap).toList();
});

/// One "coming up" card.
@immutable
class ComingUpItem {
  const ComingUpItem({
    required this.id,
    required this.eyebrow,
    required this.title,
    required this.when,
    required this.icon,
    this.route,
  });

  final String id;
  final String eyebrow;
  final String title;
  final DateTime? when;
  final IconData icon;
  final String? route;
}

final comingUpProvider = Provider<List<ComingUpItem>>((ref) {
  final now = DateTime.now();
  final items = <ComingUpItem>[];

  // Launch edition: a feature that waits adds nothing here.
  final susuWaits = ref.watch(featureLockedProvider(LaunchFeature.susu));
  final billsWaits = ref.watch(featureLockedProvider(LaunchFeature.bills));
  final mine = susuWaits
      ? const <SusuSummary>[]
      : ref.watch(susuListProvider).valueOrNull ?? const <SusuSummary>[];
  for (final s in mine) {
    final next = s.nextCycle;
    if (s.status != SusuStatus.active || next == null) continue;
    if (next.scheduledRunAt.difference(now).inDays > 14) continue;
    items.add(
      ComingUpItem(
        id: 'susu-${s.id}',
        eyebrow: next.isMe ? 'SUSU PAYOUT' : 'SUSU',
        title: next.isMe ? 'Your payout · ${s.name}' : s.name,
        when: next.scheduledRunAt,
        icon: HugeIconsSolid.userGroup,
        route: AzRoutes.susuDetail(s.id),
      ),
    );
  }

  // Bills the SERVER reports as outstanding; never inferred.
  final bills = billsWaits ? null : ref.watch(billsHubProvider).valueOrNull;
  for (final b in bills?.outstanding ?? const <SavedBillAccount>[]) {
    items.add(
      ComingUpItem(
        id: 'bill-${b.id}',
        eyebrow: 'BILL DUE',
        title: (b.alias?.isNotEmpty ?? false) ? b.alias! : b.billerName,
        when: null,
        icon: HugeIconsSolid.invoice01,
        route: AzRoutes.billsPayPath(b.id),
      ),
    );
  }

  items.sort((a, b) {
    final x = a.when, y = b.when;
    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;
    return x.compareTo(y);
  });
  return items;
});

/// The Recent filters.
enum RecentFilter { all, sent, received, susu, bills, stores }

extension RecentFilterLabel on RecentFilter {
  String get label => switch (this) {
    RecentFilter.all => 'All',
    RecentFilter.sent => 'Sent',
    RecentFilter.received => 'Received',
    RecentFilter.susu => 'Susu',
    RecentFilter.bills => 'Bills',
    RecentFilter.stores => 'Stores',
  };

  /// Whether [t] belongs under this filter. Decided from the record's own
  /// type and direction; a record that matches no specific filter still
  /// shows under All.
  bool matches(TransactionRecord t) {
    final type = t.rawType.toUpperCase();
    return switch (this) {
      RecentFilter.all => true,
      RecentFilter.sent => t.isOutbound,
      RecentFilter.received => t.isInbound,
      RecentFilter.susu => type.contains('SUSU'),
      RecentFilter.bills => type.contains('BILL'),
      RecentFilter.stores =>
        type.contains('STORE') ||
            type.contains('ORDER') ||
            type.contains('MARKETPLACE') ||
            type.contains('ESCROW') ||
            type.contains('DINE'),
    };
  }
}

// ── PEOPLE & CIRCLES ────────────────────────────────────────────────────────

/// Geometry of the zigzag: bubbles alternate between a high and a low lane,
/// each column overlapping the previous one by half a bubble.
class RecentCirclesGeometry {
  static const double bubble = 60;
  static const double step = 54; // horizontal distance between bubbles
  static const double label = 18;
  // The low lane sits below the high lane's names, so no name ever runs
  // into a bubble: two clean lanes, zigzagging.
  static const double lowLane = bubble + 6 + label + 4;
  static double get height => lowLane + bubble + 6 + label;
}

class RecentCirclesStrip extends ConsumerStatefulWidget {
  const RecentCirclesStrip({super.key, required this.colors});

  final AzamanColors colors;

  @override
  ConsumerState<RecentCirclesStrip> createState() => _RecentCirclesStripState();
}

class _RecentCirclesStripState extends ConsumerState<RecentCirclesStrip>
    with SingleTickerProviderStateMixin {
  // The drift: a few slow passes when Recent opens, then rest.
  static const int _passes = 3;
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  bool _played = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!AzMotion.of(context).travel) {
      _drift.stop();
      _drift.value = 0;
    } else if (!_played) {
      _played = true;
      _drift.repeat(count: _passes);
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final circles = ref.watch(recentCirclesProvider);
    if (circles.isEmpty) return const SizedBox.shrink();
    final colors = widget.colors;
    final width =
        AzSpace.lg * 2 +
        (circles.length - 1) * RecentCirclesGeometry.step +
        RecentCirclesGeometry.bubble +
        8;

    return Column(
      key: const ValueKey('recent-circles'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
          child: Text(
            'People & circles',
            style: AzText.caption.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
        ),
        const SizedBox(height: AzSpace.sm),
        SizedBox(
          height: RecentCirclesGeometry.height + 8,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: SizedBox(
              width: math.max(width, 0),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < circles.length; i++)
                    _placed(i, circles[i], colors),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _placed(int i, RecentCircle c, AzamanColors colors) {
    final phase = (i * 0.37) % 1.0;
    return Positioned(
      left:
          AzSpace.lg +
          i * RecentCirclesGeometry.step -
          (RecentCirclesGeometry.step * 2 - 12 - RecentCirclesGeometry.bubble) /
              2,
      top: 4 + (i.isOdd ? RecentCirclesGeometry.lowLane : 0),
      // The drift moves the bubble; it does not build it again.
      child: AnimatedBuilder(
        animation: _drift,
        child: RepaintBoundary(
          child: RecentCircleBubble(circle: c, colors: colors),
        ),
        builder: (context, bubble) {
          final a = 2 * math.pi * (_drift.value + phase);
          return Transform.translate(
            offset: Offset(math.cos(a * 0.5) * 1.5, math.sin(a) * 3.0),
            child: bubble,
          );
        },
      ),
    );
  }
}

class RecentCircleBubble extends ConsumerWidget {
  const RecentCircleBubble({
    super.key,
    required this.circle,
    required this.colors,
  });

  final RecentCircle circle;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const size = RecentCirclesGeometry.bubble;
    final accent = colors.accent;
    final label = switch (circle.kind) {
      RecentCircleKind.person => circle.title,
      RecentCircleKind.susu => 'Susu · ${circle.title}',
      RecentCircleKind.group => '${circle.title} group',
    };

    final face = switch (circle.kind) {
      RecentCircleKind.susu => Icon(
        HugeIconsSolid.userGroup,
        size: 24,
        color: colors.textPrimary,
      ),
      _ => ChatAvatar(
        imageUrl: circle.avatarUrl,
        name: circle.title,
        size: size - 10,
        circular: true,
        showOnlineDot: false,
      ),
    };

    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: ScaleTap(
        key: ValueKey('recent-circle-${circle.kind.name}-${circle.id}'),
        onTap: () => _open(context, ref),
        child: SizedBox(
          width: RecentCirclesGeometry.step * 2 - 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: size,
                height: size,
                child: CustomPaint(
                  painter: _BubblePainter(
                    accent: accent,
                    rim: colors.textTertiary,
                    progress: circle.progress,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      face,
                      if (circle.due)
                        Positioned(
                          top: 2,
                          right: 2,
                          child: Container(
                            key: const ValueKey('recent-circle-due'),
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.background,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                circle.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AzText.caption.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, WidgetRef ref) {
    AzamanHaptics.nav();
    switch (circle.kind) {
      case RecentCircleKind.susu:
        GoRouter.of(context).push(AzRoutes.susuDetail(circle.id));
      case RecentCircleKind.group:
        pushWithVerticalTransition(
          context,
          GroupChatScreen(groupId: circle.id),
        );
      case RecentCircleKind.person:
        _personSheet(context, ref);
    }
  }

  void _personSheet(BuildContext context, WidgetRef ref) {
    // Launch edition: Send and Request do not appear while sending waits;
    // Chat opens as usual.
    final sendWaits = ref.read(featureLockedProvider(LaunchFeature.send));
    void go(ChatStartAction? action) {
      Navigator.of(context).pop();
      pushWithVerticalTransition(
        context,
        FriendChatScreen(
          friendshipId: circle.id,
          friendUsername: circle.title,
          friendId: circle.friendId ?? 0,
          startAction: action,
        ),
      ).then((_) => ref.read(friendProvider).fetchFriends());
    }

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.isDark ? const Color(0xFF1B2333) : colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AzSpace.lg,
            AzSpace.lg,
            AzSpace.lg,
            AzSpace.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChatAvatar(
                imageUrl: circle.avatarUrl,
                name: circle.title,
                size: 56,
                showOnlineDot: false,
              ),
              const SizedBox(height: AzSpace.sm),
              Text(
                circle.title,
                style: AzText.titleL.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AzSpace.lg),
              Row(
                children: [
                  if (!sendWaits) ...[
                    _SheetAction(
                      key: const ValueKey('recent-person-send'),
                      icon: HugeIconsSolid.moneySend01,
                      label: 'Send',
                      colors: colors,
                      onTap: () => go(ChatStartAction.send),
                    ),
                    const SizedBox(width: AzSpace.sm),
                    _SheetAction(
                      key: const ValueKey('recent-person-request'),
                      icon: HugeIconsSolid.moneyReceive01,
                      label: 'Request',
                      colors: colors,
                      onTap: () => go(ChatStartAction.request),
                    ),
                    const SizedBox(width: AzSpace.sm),
                  ],
                  _SheetAction(
                    key: const ValueKey('recent-person-chat'),
                    icon: HugeIconsSolid.bubbleChat,
                    label: 'Chat',
                    colors: colors,
                    onTap: () => go(null),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    super.key,
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ScaleTap(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: AzSpace.md),
          decoration: BoxDecoration(
            color: colors.accent.withValues(alpha: colors.isDark ? 0.2 : 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            children: [
              Icon(icon, size: 24, color: colors.textPrimary),
              const SizedBox(height: 4),
              Text(
                label,
                style: AzText.caption.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bubble: a pale accent fill like Home's pills, a thin rim, and for a
/// susu the cycle's progress as an arc on the rim.
class _BubblePainter extends CustomPainter {
  const _BubblePainter({
    required this.accent,
    required this.rim,
    required this.progress,
  });

  final Color accent;
  final Color rim;
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.20),
            accent.withValues(alpha: 0.07),
          ],
        ).createShader(rect),
    );
    // The same soft sheen as Home's pills, on the top of the bubble.
    canvas.drawOval(
      Rect.fromLTWH(c.dx - r * 0.6, c.dy - r * 0.92, r * 1.2, r * 0.7),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = rim.withValues(alpha: 0.6),
    );
    final p = progress;
    if (p != null && p > 0) {
      canvas.drawArc(
        rect.deflate(1.5),
        -math.pi / 2,
        2 * math.pi * p,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = accent,
      );
    }
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.accent != accent || old.rim != rim || old.progress != progress;
}

// ── COMING UP ───────────────────────────────────────────────────────────────

class ComingUpStrip extends ConsumerWidget {
  const ComingUpStrip({super.key, required this.colors});

  final AzamanColors colors;

  static const _months = [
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(comingUpProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('recent-coming-up'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
          child: Text(
            'Coming up',
            style: AzText.caption.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
        ),
        const SizedBox(height: AzSpace.sm),
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: AzSpace.sm),
            itemBuilder: (context, i) {
              final it = items[i];
              final when = it.when;
              return ScaleTap(
                key: ValueKey('coming-up-${it.id}'),
                onTap: it.route == null
                    ? null
                    : () {
                        AzamanHaptics.nav();
                        GoRouter.of(context).push(it.route!);
                      },
                child: Container(
                  width: 200,
                  padding: const EdgeInsets.all(AzSpace.md),
                  decoration: BoxDecoration(
                    color: recentSurface(colors),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.accent.withValues(alpha: 0.14),
                        ),
                        child: Icon(
                          it.icon,
                          size: 20,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: AzSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              when == null
                                  ? it.eyebrow
                                  : '${it.eyebrow} · ${_months[when.month - 1]} ${when.day}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AzText.caption.copyWith(
                                color: colors.textTertiary,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              it.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AzText.body.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ── FILTER CHIPS ────────────────────────────────────────────────────────────

class RecentFilterChips extends ConsumerWidget {
  const RecentFilterChips({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.colors,
  });

  final RecentFilter selected;
  final ValueChanged<RecentFilter> onChanged;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Launch edition: no Susu or Bills chip while those features wait.
    final filters = [
      for (final f in RecentFilter.values)
        if (!(f == RecentFilter.susu &&
                ref.watch(featureLockedProvider(LaunchFeature.susu))) &&
            !(f == RecentFilter.bills &&
                ref.watch(featureLockedProvider(LaunchFeature.bills))))
          f,
    ];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        key: const ValueKey('recent-filters'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
        itemCount: filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: AzSpace.xs),
        itemBuilder: (context, i) {
          final f = filters[i];
          final on = f == selected;
          return Semantics(
            button: true,
            selected: on,
            child: GestureDetector(
              key: ValueKey('recent-filter-${f.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                AzamanHaptics.nav();
                onChanged(f);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on ? colors.textPrimary : recentSurface(colors),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: on ? colors.textPrimary : colors.border,
                  ),
                ),
                child: Text(
                  f.label,
                  style: AzText.caption.copyWith(
                    color: on ? colors.background : colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The card surface on the lower tone: the tone's own card in light mode,
/// a soft white tint in dark mode (owner: never a heavy black block).
Color recentSurface(AzamanColors colors) =>
    colors.isDark ? Colors.white.withValues(alpha: 0.08) : colors.card;

/// "Today", "Yesterday", or "Mon 6 Dec".
String recentDayLabel(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const mo = [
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
  final y = d.year == now.year ? '' : ' ${d.year}';
  return '${wd[d.weekday - 1]} ${d.day} ${mo[d.month - 1]}$y';
}
