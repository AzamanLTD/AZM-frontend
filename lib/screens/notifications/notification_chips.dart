/// The filters of the Notification Center and its header buttons, on the same
/// paper as the tickets.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/activity/activity_widgets.dart'
    show activitySquircle;
import 'package:azaman/screens/notifications/notification_groups.dart';
import 'package:azaman/screens/notifications/notification_ticket.dart'
    show notificationPaper;
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/scale_tap.dart';

/// One row of chips: a name and, when there is something in it, how many.
class NotificationChips extends ConsumerWidget {
  const NotificationChips({
    super.key,
    required this.groups,
    required this.selected,
    required this.onSelect,
  });

  /// The chips to show, each with its count.
  final List<(NotificationGroup, int)> groups;
  final NotificationGroup selected;
  final ValueChanged<NotificationGroup> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final (:paper, :ink) = notificationPaper(theme);
    final solid = dark ? Colors.white : const Color(0xFF0B1220);
    final onSolid = dark ? const Color(0xFF0B1220) : Colors.white;

    final tokens = AzMotion.tokens(context);
    final tier = azTierOf(context, ref);
    final duration = switch (tier) {
      AzTier.still => Duration.zero,
      AzTier.lite => tokens.fast,
      AzTier.full => tokens.base,
    };
    Widget chip(NotificationGroup group, int count) {
      final on = group == selected;
      final (icon, color) = switch (group) {
        NotificationGroup.all => (
          HugeIconsSolid.notification01,
          const Color(0xFF475569),
        ),
        NotificationGroup.orders => (
          HugeIconsSolid.shoppingBag01,
          InboxAction.request.color,
        ),
        NotificationGroup.money => (
          InboxAction.send.icon,
          InboxAction.send.color,
        ),
        NotificationGroup.people => (
          InboxAction.group.icon,
          InboxAction.group.color,
        ),
        NotificationGroup.security => (
          HugeIconsSolid.shield01,
          const Color(0xFF0F766E),
        ),
        NotificationGroup.updates => (
          HugeIconsSolid.informationCircle,
          InboxAction.scan.color,
        ),
        NotificationGroup.business => (
          HugeIconsSolid.store01,
          InboxAction.ticket.color,
        ),
      };
      void select() {
        AzamanHaptics.toggle();
        onSelect(group);
      }

      return Semantics(
        button: true,
        selected: on,
        label: count > 0 ? '${group.label}, $count' : group.label,
        onTap: select,
        excludeSemantics: true,
        child: ScaleTap(
          key: ValueKey('notification-chip-${group.name}'),
          onTap: select,
          scaleDown: tier == AzTier.full ? 0.97 : 1,
          child: AnimatedContainer(
            duration: duration,
            curve: tokens.decelerate,
            constraints: const BoxConstraints(
              minHeight: InboxActionPills.height,
            ),
            padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
            decoration: BoxDecoration(
              color: on ? solid : paper,
              borderRadius: BorderRadius.circular(100),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: on || tier == AzTier.still ? 1 : 0.92,
                  duration: duration,
                  curve: tokens.decelerate,
                  child: Container(
                    key: ValueKey('notification-chip-disc-${group.name}'),
                    width: InboxActionPills.iconDisc,
                    height: InboxActionPills.iconDisc,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, color: Colors.white, size: 20),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  group.label,
                  style: TextStyle(
                    color: on ? onSolid : ink.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '$count',
                    key: ValueKey('notification-chip-count-${group.name}'),
                    style: TextStyle(
                      color: on ? onSolid : ink.secondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          for (final (i, (group, count)) in groups.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            chip(group, count),
          ],
        ],
      ),
    );
  }
}

/// A header button: a squircle with a symbol, inside a 48 target.
class NotificationHeaderButton extends ConsumerWidget {
  const NotificationHeaderButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;

  /// What a screen reader says.
  final String label;

  /// Null while it is working.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:paper, :ink) = notificationPaper(ref.watch(themeProvider));
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap == null
            ? null
            : () {
                AzamanHaptics.toggle();
                onTap!();
              },
        child: ColoredBox(
          color: Colors.transparent,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: paper,
                  shape: activitySquircle(42),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: onTap == null ? ink.tertiary : ink.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
