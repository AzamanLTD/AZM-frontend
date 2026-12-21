// lib/work/eat/work_eat_tab.dart
// =============================================================================
// The Eat Work tab: Floor and Kitchen, shown by the member's rights. A role
// with both gets a switch; a role with one sees just that one. The rest of the
// role's tools sit below, as before.
// =============================================================================

import 'package:flutter/material.dart';
import 'service_scene.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/eat/work_floor_tab.dart';
import 'package:azaman/work/eat/work_kitchen_tab.dart';
import 'package:azaman/work/work_ui.dart';

class WorkEatSection extends ConsumerStatefulWidget {
  const WorkEatSection({super.key, required this.access, required this.tone});
  final StaffAccess access;
  final WorkTone tone;

  @override
  ConsumerState<WorkEatSection> createState() => _WorkEatSectionState();
}

class _WorkEatSectionState extends ConsumerState<WorkEatSection> {
  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final a = widget.access;
    final floorActive = showingFloor(a, ref);
    final both = a.canWaitTables && a.canViewKitchen;

    Widget seg(String label, bool floor) {
      final on = floorActive == floor;
      return Expanded(
        child: GestureDetector(
          key: ValueKey('eat-view-${label.toLowerCase()}'),
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              ref.read(floorChoice(a.business.id).notifier).state = floor,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? widget.tone.seed : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: on ? Colors.white : colors.textSecondary,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (both) ...[
          Container(
            padding: const EdgeInsets.all(4),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Row(children: [seg('Floor', true), seg('Kitchen', false)]),
          ),
        ],
        if (floorActive)
          WorkFloorTab(tone: widget.tone)
        else if (a.canViewKitchen)
          WorkKitchenTab(tone: widget.tone, canManage: a.canRunKitchen),
      ],
    );
  }
}
