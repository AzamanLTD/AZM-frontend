import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/screens/worker/shift_cover.dart';
import 'package:azaman/screens/worker/worker_swaps_screen.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

class WorkerShiftsScreen extends ConsumerStatefulWidget {
  const WorkerShiftsScreen({super.key});

  @override
  ConsumerState<WorkerShiftsScreen> createState() => _WorkerShiftsScreenState();
}

class _WorkerShiftsScreenState extends ConsumerState<WorkerShiftsScreen> {
  /// The shift being confirmed or sent. One at a time.
  String? _busyId;

  @override
  void initState() {
    super.initState();
    // A schedule read earlier may be old: read it again on opening.
    if (ref.exists(myShiftsProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(myShiftsProvider);
      });
    }
  }

  Widget _loading(AzamanColors colors) =>
      Center(child: CircularProgressIndicator(color: colors.accent));

  Widget _retry(AzamanColors colors, String message, VoidCallback onRetry) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ShiftCoverRetry(
            key: const ValueKey('shifts-retry'),
            colors: colors,
            message: message,
            onRetry: onRetry,
          ),
        ),
      );

  Future<void> _findCover(Shift shift) async {
    if (_busyId != null) return;
    setState(() => _busyId = shift.id);
    final workplaceId = ref.read(activeWorkplaceProvider);
    String? message;
    try {
      final agreed = await AzamanConfirmSheet.show(
        context,
        title: 'Ask for cover?',
        message:
            '${shiftWhen(shift.startTime, shift.endTime)}. Your colleagues will see this shift. It stays yours until one of them agrees and a manager approves.',
        confirmLabel: 'Ask for cover',
        cancelLabel: 'Not now',
      );
      if (agreed != true || !mounted) return;
      await ref
          .read(shiftCoverServiceProvider)
          .request(
            shiftId: shift.id,
            businessId: shift.businessProfileId,
            workplaceId: workplaceId,
          );
      message = 'Your colleagues can now see this shift.';
    } catch (error) {
      message = shiftCoverError(error);
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
        if (message != null) {
          ref.invalidate(myShiftCoversProvider);
          ref.invalidate(openSwapsProvider);
          ref.invalidate(myShiftsProvider);
          showShiftCoverMessage(context, message);
        }
      }
    }
  }

  /// The cover line under an upcoming shift, or null when there is none to
  /// show. Until the server says whether cover was asked for, nothing is
  /// offered.
  Widget? _coverRow(
    Shift shift,
    List<ShiftCover>? covers,
    AzamanColors colors,
  ) {
    if (covers == null ||
        shift.status != ShiftStatus.scheduled ||
        !shift.startTime.isAfter(DateTime.now())) {
      return null;
    }
    // Newest first, so the first match is the latest request.
    ShiftCover? latest;
    for (final cover in covers) {
      if (cover.isMine && cover.shiftId == shift.id) {
        latest = cover;
        break;
      }
    }
    final waiting = latest != null && latest.isPending;
    String? status;
    if (latest != null && latest.isPending) {
      status = latest.isClaimed
          ? '${latest.claimer} agreed to cover. Waiting for a manager.'
          : 'Cover asked for. Waiting for a colleague.';
    } else if (latest != null && latest.status == 'REJECTED') {
      final note = latest.managerNote;
      status = note == null ? 'Cover not approved' : 'Not approved: $note';
    }
    return Row(
      children: [
        Expanded(
          child: status == null
              ? const SizedBox.shrink()
              : Text(
                  status,
                  key: ValueKey('cover-status-${shift.id}'),
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
        ),
        if (!waiting)
          TextButton(
            key: ValueKey('find-cover-${shift.id}'),
            onPressed: _busyId == null ? () => _findCover(shift) : null,
            child: Text(_busyId == shift.id ? 'Asking…' : 'Find cover'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final shiftsAsync = ref.watch(myShiftsProvider);
    final coversAsync = ref.watch(myShiftCoversProvider);
    final covers = coversAsync.hasError ? null : coversAsync.valueOrNull;
    final businessId = ref.watch(scheduleBusinessIdProvider);
    final workplacesLoading = ref.watch(myWorkplacesProvider).isLoading;

    return Scaffold(
      backgroundColor: colors.scaffoldBackground,
      appBar: AppBar(
        title: const Text(
          'My Shifts',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        backgroundColor: colors.surface,
        iconTheme: IconThemeData(color: colors.textPrimary),
      ),
      body: shiftsAsync.when(
        // Trying again after a failure shows that it is working.
        skipLoadingOnRefresh: !shiftsAsync.hasError,
        loading: () => _loading(colors),
        error: (_, __) => _retry(
          colors,
          'Your shifts could not be loaded.',
          () => ref.invalidate(myShiftsProvider),
        ),
        data: (all) {
          if (businessId == null) {
            if (workplacesLoading) return _loading(colors);
            // With one business in the list there is nothing to mix up.
            if (all.map((s) => s.businessProfileId).toSet().length > 1) {
              return _retry(
                colors,
                'Your workplaces could not be loaded, so these shifts cannot be shown by workplace.',
                () => ref.invalidate(myWorkplacesProvider),
              );
            }
          }
          final shifts = businessId == null
              ? all
              : all.where((s) => s.businessProfileId == businessId).toList();
          if (shifts.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    HugeIconsStroke.calendar03,
                    size: 48,
                    color: colors.textTertiary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No shifts scheduled',
                    style: TextStyle(color: colors.textSecondary, fontSize: 15),
                  ),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: navBandScrollPadding(
              context,
              base: const EdgeInsets.all(16),
            ),
            itemCount: shifts.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                if (!coversAsync.hasError) return const SizedBox.shrink();
                return ShiftCoverRetry(
                  key: const ValueKey('cover-status-retry'),
                  colors: colors,
                  message: 'Cover requests could not be loaded.',
                  onRetry: () => ref.invalidate(myShiftCoversProvider),
                );
              }
              final shift = shifts[i - 1];
              return _ShiftTile(
                shift: shift,
                colors: colors,
                footer: _coverRow(shift, covers, colors),
              );
            },
          );
        },
      ),
    );
  }
}

class _ShiftTile extends StatelessWidget {
  final Shift shift;
  final AzamanColors colors;

  /// Asking for cover, or where the request stands.
  final Widget? footer;
  const _ShiftTile({required this.shift, required this.colors, this.footer});

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (shift.status) {
      ShiftStatus.clockedIn => colors.success,
      ShiftStatus.clockedOut => colors.textSecondary,
      ShiftStatus.late => colors.warning,
      ShiftStatus.noShow => colors.danger,
      ShiftStatus.scheduled => colors.accent,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  HugeIconsStroke.clock01,
                  color: statusColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shiftWhen(shift.startTime, shift.endTime),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (shift.shiftLabel != null)
                      Text(
                        shift.shiftLabel!,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    Text(
                      '${shift.durationHours.toStringAsFixed(1)}h${shift.breakMinutes != null ? ' · ${shift.breakMinutes}min break' : ''}',
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  shift.status.name.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          ?footer,
        ],
      ),
    );
  }
}
