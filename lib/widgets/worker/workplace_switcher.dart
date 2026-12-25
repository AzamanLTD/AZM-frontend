// =============================================================================
// WORKPLACE SWITCHER — for a member who works at more than one place
//
// A card at the top of the worker hub: the business the hub is showing, its
// line of work and the member's role there. With two or more jobs it opens a
// sheet to pick another; with one (or none listed) there is nothing to switch
// and the card does not appear. Picking asks every worker screen to read again
// for the new job, so the shifts, pay, team and tools are that job's.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/worker_provider.dart';
import 'package:hugeicons_pro/hugeicons.dart';

IconData workplaceIcon(String vertical) {
  switch (vertical.toLowerCase()) {
    case 'eat':
      return HugeIconsStroke.restaurant01;
    case 'shop':
      return HugeIconsStroke.store01;
    case 'stay':
      return HugeIconsStroke.hotel01;
    case 'ride':
      return HugeIconsStroke.bus01;
    case 'fuel':
      return HugeIconsStroke.fuelStation;
    default:
      return HugeIconsStroke.briefcase01;
  }
}

/// Asks every worker screen to read again, for the job just picked.
void refreshWorkerData(WidgetRef ref) {
  ref.invalidate(myEmployeeProvider);
  ref.invalidate(workerDashboardProvider);
  ref.invalidate(staffAccessProvider);
  ref.invalidate(myShiftsProvider);
  ref.invalidate(myPayrollProvider);
  ref.invalidate(myEwaProvider);
  ref.invalidate(myFeedbackProvider);
  ref.invalidate(myTimeOffProvider);
}

/// The same, for code that holds a container rather than a widget ref.
void refreshWorkerContainer(ProviderContainer c) {
  c.invalidate(myEmployeeProvider);
  c.invalidate(workerDashboardProvider);
  c.invalidate(staffAccessProvider);
  c.invalidate(myShiftsProvider);
  c.invalidate(myPayrollProvider);
  c.invalidate(myEwaProvider);
  c.invalidate(myFeedbackProvider);
  c.invalidate(myTimeOffProvider);
}

class WorkplaceSwitcher extends ConsumerWidget {
  const WorkplaceSwitcher({super.key, required this.colors});

  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(myWorkplacesProvider).valueOrNull ?? const [];
    final current = ref.watch(currentWorkplaceProvider);
    if (current == null || all.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: colors.surface as Color,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          key: const ValueKey('workplace-switcher'),
          borderRadius: BorderRadius.circular(20),
          onTap: () => _pick(context, ref, all, current),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  _Tile(workplace: current, colors: colors),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.businessName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary as Color,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${current.vertical} · ${current.roleLabel}',
                          style: TextStyle(
                            color: colors.textSecondary as Color,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${all.length} jobs',
                    style: TextStyle(
                      color: colors.textTertiary as Color,
                      fontSize: 12,
                    ),
                  ),
                  Icon(
                    HugeIconsStroke.unfoldMore,
                    color: colors.textTertiary as Color,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    List<Workplace> all,
    Workplace current,
  ) async {
    final picked = await showModalBottomSheet<Workplace>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8, left: 4),
                child: Text(
                  'Where are you working?',
                  style: TextStyle(
                    color: colors.textPrimary as Color,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final w in all)
                ListTile(
                  key: ValueKey('workplace-${w.id}'),
                  minVerticalPadding: 12,
                  leading: _Tile(workplace: w, colors: colors),
                  title: Text(
                    w.businessName,
                    style: TextStyle(
                      color: colors.textPrimary as Color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '${w.vertical} · ${w.roleLabel}',
                    style: TextStyle(color: colors.textSecondary as Color),
                  ),
                  trailing: w.id == current.id
                      ? Icon(HugeIconsStroke.tick02, color: colors.accent as Color)
                      : null,
                  onTap: () => Navigator.of(sheet).pop(w),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || picked.id == current.id) return;
    ref.read(activeWorkplaceProvider.notifier).state = picked.id;
    refreshWorkerData(ref);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.workplace, required this.colors});

  final Workplace workplace;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: (colors.accent as Color).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        workplaceIcon(workplace.vertical),
        color: colors.accent as Color,
        size: 22,
      ),
    );
  }
}
