// =============================================================================
// ON SHIFT CARD — the big switch in the profile drawer (employees only)
//
// Uber's "Go online" idea for staff: one clear control under the profile. It
// shows ON only once the server has confirmed the clock-in; while the request
// is out it says it is waiting. Turning it off asks what is still open first.
// Renders nothing for anyone who is not an active employee.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/widgets/worker/workplace_switcher.dart';
import 'package:azaman/work/work_clock_screen.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_sheets.dart';
import 'package:azaman/work/work_shell_screen.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

class WorkOnShiftCard extends ConsumerWidget {
  const WorkOnShiftCard({super.key, required this.onClose});

  /// Closes the drawer before anything opens over the app.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final employee = ref.watch(myEmployeeProvider).valueOrNull;
    final session = ref.watch(workSessionProvider);
    // A failed read of the employee (no network) must not hide the switch
    // while a clock-in or clock-out is open: that is when it is needed most.
    if (employee == null && session.phase == WorkPhase.off) {
      return const SizedBox.shrink();
    }
    final all = ref.watch(myWorkplacesProvider).valueOrNull ?? const [];
    final current = ref.watch(currentWorkplaceProvider);
    final w = session.workplace ?? current;
    final tone = WorkTone.of(w);

    final on =
        session.phase == WorkPhase.onShift ||
        session.phase == WorkPhase.clockOutSending ||
        session.phase == WorkPhase.clockOutQueued;
    final waiting = session.phase == WorkPhase.clockingIn;

    String subtitle;
    if (waiting) {
      subtitle = 'Waiting for ${w?.businessName ?? 'the workplace'} to confirm';
    } else if (session.phase == WorkPhase.clockOutQueued) {
      subtitle = 'Clock-out not sent. Waiting for network.';
    } else if (on) {
      subtitle =
          'On shift at ${w?.businessName ?? 'work'}'
          '${session.confirmedAt == null ? '' : ' since ${workClock(session.confirmedAt!)}'}';
    } else {
      subtitle = 'Start work. Calls still ring.';
    }

    Future<void> toggle() async {
      final nav = Navigator.of(context, rootNavigator: true);
      final container = ProviderScope.containerOf(context);
      final notifier = container.read(workSessionProvider.notifier);

      bool currentMember() =>
          nav.mounted &&
          identical(notifier, container.read(workSessionProvider.notifier));

      // The clock page, then Today once the server has confirmed.
      Future<void> clockThenToday() async {
        if (!nav.mounted) return;
        await openWorkClock(nav.context);
        if (nav.mounted &&
            currentMember() &&
            container.read(workSessionProvider).phase == WorkPhase.onShift) {
          await openWorkMode(nav.context);
        }
      }

      if (waiting) {
        onClose();
        await openWorkClock(nav.context);
        return;
      }
      onClose();
      if (on) {
        final res = await showEndShiftSheet(nav.context);
        if (res == null || !currentMember()) return;
        notifier.endShift(handOverTo: res.handOverTo);
        if (nav.mounted) {
          await openWorkClock(nav.context, clockOut: true);
        }
        return;
      }
      if (all.length > 1) {
        final choice = await showWorkplaceChooser(
          nav.context,
          workplaces: all,
          preselectId: current?.id,
        );
        if (choice == null || !currentMember()) return;
        if (choice.action == WorkChoiceAction.myBusiness) {
          container.read(activeWorkplaceProvider.notifier).state =
              choice.workplace.id;
          refreshWorkerContainer(container);
          if (nav.mounted) await openWorkMode(nav.context);
          return;
        }
        notifier.clockIn(choice.workplace);
        await clockThenToday();
        return;
      }
      final only = current ?? (all.isEmpty ? null : all.first);
      if (only == null) {
        if (nav.mounted) await openWorkMode(nav.context);
        return;
      }
      notifier.clockIn(only);
      await clockThenToday();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Container(
        key: const ValueKey('work-on-shift-card'),
        decoration: BoxDecoration(
          color: tone.upper,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () {
              if (on || waiting) {
                onClose();
                openWorkMode(
                  Navigator.of(context, rootNavigator: true).context,
                );
              } else {
                toggle();
              }
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: ShapeDecoration(
                      color: tone.upperSoft,
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                    ),
                    child: waiting
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: AzTurning(color: Colors.white),
                          )
                        : Icon(
                            HugeIconsStroke.shutDown,
                            color: on ? const Color(0xFF34C77B) : Colors.white,
                            size: 24,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'On Shift',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tone.onUpperMuted,
                            fontSize: 12,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    label: 'On Shift',
                    toggled: on,
                    child: Switch(
                      key: const ValueKey('work-on-shift-switch'),
                      value: on,
                      activeThumbColor: Colors.white,
                      activeTrackColor: const Color(0xFF34C77B),
                      inactiveThumbColor: Colors.white,
                      inactiveTrackColor: const Color(0xFF3C4E70),
                      onChanged: waiting ? null : (_) => toggle(),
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
