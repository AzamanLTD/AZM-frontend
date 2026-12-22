// lib/work/eat/work_eat_tab.dart
// =============================================================================
// Staff can switch between the stations assigned to them at this restaurant.
// =============================================================================

import 'package:flutter/material.dart';
import 'service_scene.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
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
    final hasTill = canTakeaway(a);
    final till = showingTakeaway(a, ref);
    final store = a.business.id;
    // Keep an unfinished order when the cashier checks the kitchen.
    if (hasTill) {
      ref.watch(tillCartProvider(store).select((cart) => cart.count));
    }
    final switchable =
        (a.canWaitTables && a.canViewKitchen) ||
        (hasTill && (a.canWaitTables || a.canViewKitchen));

    Widget seg(String label, bool? floor) {
      final on = floor == null ? till : !till && floorActive == floor;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: InkWell(
            key: ValueKey('eat-view-${label.toLowerCase()}'),
            onTap: () {
              ref.read(takeawayChoice(store).notifier).state = floor == null;
              if (floor != null) {
                ref.read(floorChoice(store).notifier).state = floor;
              }
            },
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
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (switchable) ...[
          Container(
            padding: const EdgeInsets.all(4),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                if (a.canWaitTables) seg('Floor', true),
                if (a.canViewKitchen) seg('Kitchen', false),
                if (hasTill) seg('Till', null),
              ],
            ),
          ),
        ],
        if (till) ...[
          Text(
            'Takeaway cash sales only. Give the order to the kitchen separately.',
            style: TextStyle(color: colors.textSecondary),
          ),
          const SizedBox(height: 12),
          WorkTillTab(
            key: ValueKey('eat-till-$store'),
            workplaceId: store,
            bizId: a.business.bizId,
            tone: widget.tone,
            takeaway: true,
          ),
        ] else if (floorActive)
          WorkFloorTab(tone: widget.tone)
        else if (a.canViewKitchen)
          WorkKitchenTab(tone: widget.tone, canManage: a.canRunKitchen),
      ],
    );
  }
}
