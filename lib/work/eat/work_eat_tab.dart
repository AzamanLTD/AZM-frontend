// lib/work/eat/work_eat_tab.dart
// =============================================================================
// Staff can switch between the stations assigned to them at this restaurant.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/work/eat/work_bookings_tab.dart';
import 'package:azaman/work/eat/work_floor_tab.dart';
import 'package:azaman/work/eat/work_kitchen_tab.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/work_ui.dart';

class WorkEatSection extends ConsumerWidget {
  const WorkEatSection({super.key, required this.access, required this.tone});
  final StaffAccess access;
  final WorkTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final store = access.business.id;
    final views = eatViewsFor(access);
    final open = eatViewOf(access, ref);
    // Keep an unfinished order when the cashier checks the kitchen.
    if (views.contains(EatView.till)) {
      ref.watch(tillCartProvider(store).select((cart) => cart.count));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (views.length > 1)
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
                for (final v in views)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: v == open,
                      child: InkWell(
                        key: ValueKey('eat-view-${v.name}'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () =>
                            ref.read(eatViewChoice(store).notifier).state = v,
                        child: Container(
                          height: 48,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: v == open ? tone.seed : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              v.label,
                              style: TextStyle(
                                color: v == open
                                    ? Colors.white
                                    : colors.textSecondary,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ...switch (open) {
          EatView.floor => [WorkFloorTab(tone: tone, access: access)],
          EatView.kitchen => [
            WorkKitchenTab(
              tone: tone,
              canManage: access.canRunKitchen,
              canSet: access.can('settings.manage'),
            ),
          ],
          EatView.bookings => [WorkBookingsTab(tone: tone, access: access)],
          EatView.till => [
            Text(
              'Takeaway, paid in cash. The kitchen gets the order at once.',
              style: TextStyle(color: colors.textSecondary),
            ),
            const SizedBox(height: 12),
            WorkTillTab(
              key: ValueKey('eat-till-$store'),
              workplaceId: store,
              bizId: access.business.bizId,
              tone: tone,
              takeaway: true,
            ),
          ],
          null => const [],
        },
      ],
    );
  }
}
