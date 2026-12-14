// =============================================================================
// AZAMAN — STORE REWARDS: THE PIECES
//
// The progress ring, the squircle store avatar, a store progress card, a
// voucher card, the weekly draw card and the honest state panels.
//
// Rules held here:
//   * two-tone: these sit on the LOWER tone, using [AzTwoTone.lowerCard];
//   * squircle avatars (continuous corners), Hugeicons, no glow, no shadow;
//   * the ring animates only on the Full visual tier; Lite and Still draw the
//     final ring at once (reduced motion always resolves to Still);
//   * an unknown value reads "—", never 0; nothing says "won" or "used" until
//     the server has said so;
//   * every tap target is at least 48dp and nothing has a fixed height, so
//     large text grows the card instead of clipping it.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/rewards/rewards_text.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

const double kRewardsMinTarget = 48;

/// A rounded-square (squircle) store avatar with the store's first letter.
class RewardsAvatar extends StatelessWidget {
  const RewardsAvatar({
    super.key,
    required this.name,
    required this.tone,
    this.size = 44,
  });

  final String? name;
  final AzTwoTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: tone.lower.accent.withValues(alpha: 0.16),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(size * 0.46),
          ),
        ),
        child: Text(
          initialOf(name),
          style: AzText.title.copyWith(
            color: tone.lowerInk,
            fontSize: size * 0.4,
          ),
        ),
      ),
    );
  }
}

/// A ring that fills toward the next reward, with [child] (the avatar) inside.
/// [fraction] null means the server could not say: the ring stays empty.
class RewardsRing extends ConsumerWidget {
  const RewardsRing({
    super.key,
    required this.fraction,
    required this.tone,
    required this.child,
    this.size = 72,
  });

  final double? fraction;
  final AzTwoTone tone;
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = fraction ?? 0.0;
    final animate = azTierOf(context, ref) == AzTier.full;
    Widget painter(double value) => CustomPaint(
      painter: _RingPainter(
        fraction: value,
        track: tone.lowerTrack,
        ink: tone.lower.accent,
      ),
      child: Center(child: child),
    );
    return SizedBox(
      width: size,
      height: size,
      child: animate
          ? TweenAnimationBuilder<double>(
              key: const ValueKey('rewards-ring-animated'),
              tween: Tween<double>(begin: 0, end: target),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => painter(v),
            )
          : KeyedSubtree(
              key: const ValueKey('rewards-ring-still'),
              child: painter(target),
            ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.track,
    required this.ink,
  });

  final double fraction;
  final Color track;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.0;
    final rect = Offset.zero & size;
    final inset = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(inset, 0, math.pi * 2, false, base);
    if (fraction <= 0) return;
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = ink;
    canvas.drawArc(inset, -math.pi / 2, math.pi * 2 * fraction, false, fill);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.track != track || old.ink != ink;
}

/// A calm card on the lower tone.
class RewardsCard extends StatelessWidget {
  const RewardsCard({super.key, required this.tone, required this.child});

  final AzTwoTone tone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
      ),
      child: child,
    );
  }
}

/// A full-width, 48dp-minimum text button on the lower tone.
class RewardsButton extends StatelessWidget {
  const RewardsButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.tone,
    this.icon,
    this.filled = true,
  });

  final String label;
  final VoidCallback? onTap;
  final AzTwoTone tone;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final bg = filled ? tone.lowerInk : Colors.transparent;
    final fg = filled ? tone.lowerFill : tone.lowerInk;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: Material(
        color: bg,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: filled
              ? BorderSide.none
              : BorderSide(color: tone.lowerTrack, width: 1.5),
        ),
        child: InkWell(
          customBorder: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kRewardsMinTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: AzText.button.copyWith(color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One store: avatar in a progress ring, the next step in plain words, the
/// streak when the server sent one, and the weekly draw underneath.
class StoreProgressCard extends StatelessWidget {
  const StoreProgressCard({super.key, required this.store, required this.tone});

  final StoreProgress store;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final name = store.businessName;
    final closest = store.closestRule;
    final streak = streakLabel(store);
    final active = store.isActive;
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;

    final String headline;
    String? detail;
    if (store.excluded != null) {
      headline = 'Rewards are not available for your account at this store.';
    } else if (!active) {
      headline = switch (store.programState) {
        'PAUSED' => 'Rewards are paused at this store.',
        'NOT_STARTED' => 'Rewards here have not started yet.',
        'ENDED' => 'Rewards here have ended.',
        'PLATFORM_OFF' => 'Rewards are switched off for now.',
        'NONE' => 'This store has no rewards.',
        _ => kUnknown,
      };
    } else if (closest != null) {
      headline = ruleHeadline(closest);
      detail = ruleDetail(closest);
    } else {
      headline = store.rules.isEmpty
          ? kUnknown
          : ruleHeadline(store.rules.first);
    }

    final ringFraction = active ? closest?.fraction : null;
    final orders = store.orderCount;

    return RewardsCard(
      tone: tone,
      child: Semantics(
        container: true,
        label: '${name ?? 'Store'}. $headline',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                RewardsRing(
                  fraction: ringFraction,
                  tone: tone,
                  child: RewardsAvatar(name: name, tone: tone),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name ?? kUnknown,
                        style: AzText.title.copyWith(color: ink),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        headline,
                        key: const ValueKey('store-headline'),
                        style: AzText.body.copyWith(color: ink),
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 2),
                        Text(detail, style: AzText.bodyS.copyWith(color: soft)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (streak != null)
                  _Chip(
                    label: streak,
                    tone: tone,
                    icon: HugeIconsStroke.medal01,
                  ),
                _Chip(
                  label: orders == null
                      ? 'Orders $kUnknown'
                      : '$orders ${orders == 1 ? 'order' : 'orders'} counted',
                  tone: tone,
                  icon: HugeIconsStroke.shoppingBag01,
                ),
                _Chip(
                  label: store.vouchersAvailable == null
                      ? 'Vouchers $kUnknown'
                      : '${store.vouchersAvailable} '
                            '${store.vouchersAvailable == 1 ? 'voucher' : 'vouchers'} ready',
                  tone: tone,
                  icon: HugeIconsStroke.giftCard,
                ),
              ],
            ),
            if (active) ...[
              const SizedBox(height: 12),
              DrawCard(businessId: store.businessProfileId, tone: tone),
            ],
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.tone, required this.icon});

  final String label;
  final AzTwoTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: ShapeDecoration(
        color: tone.lowerTrack,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: tone.lowerSecondaryInk),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: AzText.label.copyWith(color: tone.lowerInk),
            ),
          ),
        ],
      ),
    );
  }
}

/// This week's draw at one store. Status only: it never says "won" unless the
/// server's own `youWon` is true, and it shows nobody else's entries.
class DrawCard extends ConsumerWidget {
  const DrawCard({super.key, required this.businessId, required this.tone});

  final String businessId;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draw = ref.watch(rewardsDrawProvider(businessId));
    return draw.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => _drawBox(
        tone,
        title: 'Weekly draw',
        lines: [
          e is RewardsOffline
              ? 'Offline. Draw status $kUnknown'
              : 'Draw status $kUnknown',
        ],
      ),
      data: (d) {
        final last = d.lastDraw;
        final lines = <String>[];
        if (d.drawActive) {
          lines.add(
            d.myEntries == null
                ? 'Your entries this week: $kUnknown'
                : 'Your entries this week: ${d.myEntries}',
          );
          if (d.closesAt != null) {
            lines.add(
              'Closes ${dayText(d.closesAt)} at ${timeText(d.closesAt)}',
            );
          }
        }
        if (last != null) {
          if (last.youWon == true) {
            lines.add('You won the last draw. Your prize is in your vouchers.');
          } else if (last.status == 'DONE' && last.winnersDrawn != null) {
            lines.add('The last draw has been made.');
          } else if (last.status == 'SKIPPED') {
            lines.add('The last draw was skipped.');
          }
          if (last.namedWinners.isNotEmpty) {
            lines.add(
              'Winners who chose to be named: ${last.namedWinners.join(', ')}',
            );
          }
        }
        if (!d.drawActive && last == null) return const SizedBox.shrink();
        return _drawBox(tone, title: 'Weekly draw', lines: lines);
      },
    );
  }

  Widget _drawBox(
    AzTwoTone tone, {
    required String title,
    required List<String> lines,
  }) {
    return Container(
      key: const ValueKey('draw-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(
        color: tone.lowerFill.withValues(alpha: 0.55),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            HugeIconsStroke.calendar03,
            size: 20,
            color: tone.lowerSecondaryInk,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AzText.label.copyWith(color: tone.lowerInk)),
                for (final l in lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      l,
                      style: AzText.bodyS.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One voucher. Available ones carry a "Show code" button; used, expired and
/// cancelled ones are plain and say so.
class VoucherCard extends StatelessWidget {
  const VoucherCard({
    super.key,
    required this.voucher,
    required this.tone,
    this.onShowCode,
  });

  final Voucher voucher;
  final AzTwoTone tone;
  final VoidCallback? onShowCode;

  @override
  Widget build(BuildContext context) {
    final r = voucher.reward;
    final title = r?.title ?? kUnknown;
    final condition = voucherCondition(r);
    final String status;
    switch (voucher.status) {
      case 'AVAILABLE':
        status = validity(voucher);
      case 'REDEEMED':
        status = 'Used ${dayText(voucher.redeemedAt)}';
      case 'EXPIRED':
        status = 'Expired ${dayText(voucher.expiresAt)}';
      case 'REVOKED':
        status = 'Cancelled by the store';
      default:
        status = kUnknown;
    }
    final dim = !voucher.isAvailable;
    final ink = dim ? tone.lowerSecondaryInk : tone.lowerInk;
    return RewardsCard(
      tone: tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RewardsAvatar(name: voucher.businessName, tone: tone, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      voucher.businessName ?? kUnknown,
                      style: AzText.label.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(title, style: AzText.title.copyWith(color: ink)),
                    if (condition != null) ...[
                      const SizedBox(height: 2),
                      Text(condition, style: AzText.body.copyWith(color: ink)),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      status,
                      style: AzText.bodyS.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (voucher.isAvailable && onShowCode != null) ...[
            const SizedBox(height: 12),
            RewardsButton(
              label: 'Show code',
              icon: HugeIconsStroke.qrCode,
              tone: tone,
              onTap: onShowCode,
            ),
          ],
        ],
      ),
    );
  }
}

/// An honest panel for loading, empty, offline, not-available and failed
/// states.
class RewardsStatePanel extends StatelessWidget {
  const RewardsStatePanel({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final AzTwoTone tone;
  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 24, 8, 24),
      child: Column(
        children: [
          Icon(icon, size: 36, color: tone.lowerSecondaryInk),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AzText.title.copyWith(color: tone.lowerInk),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            RewardsButton(
              label: actionLabel!,
              onTap: onAction,
              tone: tone,
              filled: false,
            ),
          ],
        ],
      ),
    );
  }
}

/// Maps a failure from the repository to the matching state panel.
Widget rewardsFailurePanel(
  Object error,
  AzTwoTone tone, {
  required VoidCallback onRetry,
  required String what,
}) {
  if (error is RewardsNotAvailable) {
    return RewardsStatePanel(
      tone: tone,
      icon: HugeIconsStroke.clock01,
      title: 'Rewards are not available yet',
      body:
          'Stores will start offering rewards soon. Your $what will show '
          'here when they do.',
    );
  }
  if (error is RewardsOffline) {
    return RewardsStatePanel(
      tone: tone,
      icon: HugeIconsStroke.wifiDisconnected01,
      title: 'You are offline',
      body: 'Connect to the internet to see your $what.',
      actionLabel: 'Try again',
      onAction: onRetry,
    );
  }
  return RewardsStatePanel(
    tone: tone,
    icon: HugeIconsStroke.alert02,
    title: 'Could not load your $what',
    body: error is RewardsRefused ? error.message : 'Something went wrong.',
    actionLabel: 'Try again',
    onAction: onRetry,
  );
}
