import 'package:flutter/material.dart';
import 'package:azaman/config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/widgets/az_loading.dart';

// The demo uses a job key for requests and a separate business ID for access.
String? _hotelId(HotelStaffService service) {
  final id = service.workplaceId;
  return AppConfig.demoMode && id == 'stay' ? 'biz-stay' : id;
}

class RoomInspections extends ConsumerWidget {
  const RoomInspections({super.key, required this.businessId});
  final String businessId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(staffAccessProvider);
    final service = ref.watch(hotelStaffServiceProvider);
    final staff = access.asData?.value;
    if (staff == null ||
        !staff.canInspectRooms ||
        staff.business.id != businessId ||
        _hotelId(service) != businessId) {
      return SettingsPage(
        title: 'Room inspections',
        lower: (_, tone, look) => access.isLoading
            ? const Center(child: AzTurning(size: 26))
            : SettingsProblem(
                tone: tone,
                text: 'Check your workplace and inspection access.',
                onRetry: () => ref.invalidate(staffAccessProvider),
              ),
      );
    }
    return _Queue(key: ObjectKey(service), service: service);
  }
}

class _Queue extends ConsumerStatefulWidget {
  const _Queue({super.key, required this.service});
  final HotelStaffService service;
  @override
  ConsumerState<_Queue> createState() => _QueueState();
}

class _QueueState extends ConsumerState<_Queue> {
  // Only build another batch of cards on demand. The review check must
  // always search the entire fresh board, even if a task has moved down.
  static const _batch = 20;
  int visible = _batch;
  late Future<List<HousekeepingTask>> board = widget.service.inspections();
  final note = TextEditingController();
  String? reviewing;
  bool busy = false;
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    if (busy) return;
    note.clear();
    setState(() {
      reviewing = null;
      board = widget.service.inspections();
    });
    try {
      await board;
    } catch (_) {
      // The FutureBuilder shows the retry action.
    }
  }

  bool get current {
    if (!mounted ||
        !identical(widget.service, ref.read(hotelStaffServiceProvider))) {
      return false;
    }
    final staff = ref.read(staffAccessProvider).asData?.value;
    return staff != null &&
        staff.canInspectRooms &&
        staff.business.id == _hotelId(widget.service);
  }

  Future<void> decide(HousekeepingTask task, bool passed) async {
    if (busy || !current) return;
    final reason = note.text.trim();
    if (!passed && reason.isEmpty) {
      showStaffNote(context, 'Say what needs to be fixed.');
      return;
    }
    setState(() => busy = true);
    String message;
    try {
      // A task can be sent back and completed again under the same ID.
      final latest = await widget.service.inspections();
      if (!current) return;
      if (!latest.any(
        (t) =>
            t.id == task.id &&
            t.room?.id == task.room?.id &&
            t.completedAt == task.completedAt,
      )) {
        message = 'This task changed. Review the latest work.';
      } else {
        await widget.service.inspect(task, passed: passed, note: reason);
        if (!current) return;
        ref.invalidate(myRoomsProvider);
        ref.invalidate(frontDeskDayProvider);
        message = passed ? 'Inspection passed.' : 'Sent back for rework.';
      }
    } catch (_) {
      message =
          'Inspection not confirmed. Check the updated list before trying again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted || !current) return;
    showStaffNote(context, message);
    await refresh();
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Room inspections',
    onRefresh: busy || reviewing != null ? null : refresh,
    lower: (_, tone, look) => FutureBuilder<List<HousekeepingTask>>(
      future: board,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: AzTurning(size: 26));
        }
        if (!snapshot.hasData) {
          return SettingsProblem(
            tone: tone,
            text: 'Could not load finished work.',
            onRetry: refresh,
          );
        }
        final tasks = snapshot.requireData;
        Widget action(String label, VoidCallback tap, {bool solid = false}) =>
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: SettingsButton(
                look: look,
                label: label,
                solid: solid,
                onTap: busy ? null : tap,
              ),
            );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsGroupTitle(
              tasks.isEmpty
                  ? 'No finished work waiting'
                  : 'Awaiting inspection',
              look: look,
            ),
            for (final task in tasks.take(visible))
              Padding(
                key: ValueKey(task.id),
                padding: const EdgeInsets.only(bottom: 12),
                child: StaffCard(
                  tone: tone,
                  child: DefaultTextStyle(
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 16,
                      height: 1.4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Room ${task.room!.number}',
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(task.label),
                        Text(
                          '${MaterialLocalizations.of(context).formatMediumDate(task.completedAt!)} · ${TimeOfDay.fromDateTime(task.completedAt!).format(context)}',
                        ),
                        const SizedBox(height: 12),
                        if (reviewing == task.id) ...[
                          if (task.description case final String text)
                            Text(text),
                          for (final item in task.checklist)
                            Text(
                              '${item.task} · ${switch (item.done) {
                                true => "Done",
                                false => "Not done",
                                null => "—",
                              }}',
                            ),
                          if (task.afterPhotoUrl case final String url
                              when Uri.tryParse(url)?.scheme == 'https')
                            Image.network(
                              url,
                              height: 200,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  const Text('Photo unavailable'),
                            ),
                          TextField(
                            controller: note,
                            enabled: !busy,
                            maxLength: 500,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              labelText: 'Inspection note',
                              helperText: 'Required for rework',
                            ),
                          ),
                          if (busy)
                            const Center(child: AzTurning(size: 24))
                          else ...[
                            action(
                              'Pass inspection',
                              () => decide(task, true),
                              solid: true,
                            ),
                            const SizedBox(height: 8),
                            action('Send back', () => decide(task, false)),
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: () {
                                note.clear();
                                setState(() => reviewing = null);
                              },
                              child: const Text('Cancel'),
                            ),
                          ],
                        ] else if (reviewing == null)
                          action(
                            'Review',
                            () => setState(() => reviewing = task.id),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (tasks.length > visible && reviewing == null)
              action(
                'Show more (${tasks.length - visible} left)',
                () => setState(() => visible += _batch),
              ),
          ],
        );
      },
    ),
  );
}
