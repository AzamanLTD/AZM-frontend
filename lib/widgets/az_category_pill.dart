import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The selectable sibling of the chat action pills. The surrounding surface
/// supplies its own paper and ink, including a restaurant's branded palette.
class AzCategoryPill extends ConsumerWidget {
  const AzCategoryPill({
    super.key,
    this.tapKey,
    this.discKey,
    required this.label,
    required this.semantics,
    required this.icon,
    required this.discColor,
    required this.selected,
    required this.paper,
    required this.ink,
    required this.solid,
    required this.onSolid,
    required this.onTap,
    this.trailing,
    this.action = false,
    this.discInk = Colors.white,
  });

  final Key? tapKey;
  final Key? discKey;
  final String label;
  final String semantics;
  final IconData icon;
  final Color discColor;
  final bool selected;
  final Color paper;
  final Color ink;
  final Color solid;
  final Color onSolid;
  final VoidCallback? onTap;

  /// Actions share the pill silhouette without reporting a selected tab.
  final bool action;
  final Color discInk;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motion = AzControlMotion.of(context, ref);
    final duration = motion.selection;
    return Semantics(
      button: true,
      selected: action ? null : selected,
      enabled: onTap != null,
      label: semantics,
      onTap: onTap,
      excludeSemantics: true,
      child: ScaleTap(
        key: tapKey,
        onTap: onTap,
        scaleDown: motion.pressedScale,
        child: AnimatedContainer(
          duration: duration,
          curve: motion.curve,
          constraints: const BoxConstraints(minHeight: InboxActionPills.height),
          padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
          decoration: BoxDecoration(
            color: selected ? solid : paper,
            borderRadius: BorderRadius.circular(100),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: selected || !motion.moving ? 1 : 0.92,
                duration: duration,
                curve: motion.curve,
                child: Container(
                  key: discKey,
                  width: InboxActionPills.iconDisc,
                  height: InboxActionPills.iconDisc,
                  decoration: BoxDecoration(
                    color: discColor,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, color: discInk, size: 20),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  maxLines: action ? null : 1,
                  style: TextStyle(
                    color: selected ? onSolid : ink,
                    fontSize: 15,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}
