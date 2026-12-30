// =============================================================================
// Pieces shared by the hotel staff screens in the work hub (My rooms, Front
// desk): the lower-tone card, small pill buttons, the error wording, and the
// "something is wrong with this room" sheet with its optional photo.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

/// The server's own words when it gave some, else [fallback].
String staffSaid(Object e, String fallback) =>
    e is ApiException && e.message.isNotEmpty ? e.message : fallback;

/// The workplace and rights a room action was opened under. A sheet keeps it,
/// so what it sends goes to the hotel whose room it names, or nowhere.
class RoomJob {
  RoomJob._(this._scope, this.service, this._access, this._may);

  /// [may] is the right the action needs.
  factory RoomJob.of(
    BuildContext context, {
    required bool Function(StaffAccess) may,
  }) {
    final scope = ProviderScope.containerOf(context, listen: false);
    final service = scope.read(hotelStaffServiceProvider);
    final access = scope.exists(staffAccessProvider)
        ? scope.read(staffAccessProvider).asData?.value
        : null;
    final id = service.workplaceId;
    // Rights at another business say nothing here, as when an owner opens
    // their own hotel while a different job is selected.
    final applies = access != null && (id == null || access.business.id == id);
    return RoomJob._(scope, service, applies ? access : null, may);
  }

  final ProviderContainer _scope;
  final HotelStaffService service;
  final StaffAccess? _access;
  final bool Function(StaffAccess) _may;

  /// What changed since, in words; null when nothing is known to have. Rights
  /// that are loading or failed to load are unknown, and the server decides.
  String? get changed {
    if (!identical(service, _scope.read(hotelStaffServiceProvider))) {
      return 'Your workplace changed.';
    }
    final before = _access;
    if (before == null ||
        !_may(before) ||
        !_scope.exists(staffAccessProvider)) {
      return null;
    }
    final answer = _scope.read(staffAccessProvider).asData;
    if (answer == null) return null;
    final now = answer.value;
    if (now != null && now.business.id != before.business.id) {
      return 'Your workplace changed.';
    }
    return now == null || !_may(now) ? 'Your access changed.' : null;
  }

  /// Reads the lists again, unless they now belong to another workplace.
  void reload() {
    if (!identical(service, _scope.read(hotelStaffServiceProvider))) return;
    _scope.invalidate(frontDeskDayProvider);
    _scope.invalidate(myRoomsProvider);
  }
}

/// Closes the sheet at [context] and nothing else. While a sheet slides away it
/// is still mounted, and a plain pop would close the page under it.
void closeStaffSheet<T>(BuildContext context, T result) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  if (route.isCurrent) {
    route.navigator!.pop(result);
  } else {
    route.navigator!.removeRoute(route, result);
  }
}

/// Takes a photo with the camera; null when the person backs out. A provider
/// so tests can hand over a file without a camera.
final staffPhotoPickerProvider = Provider<Future<File?> Function()>((ref) {
  return () async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 80,
    );
    return picked == null ? null : File(picked.path);
  };
});

void showStaffNote(
  BuildContext context,
  String text, {
  bool aboveWorkNav = false,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(azMessage(text));
}

class StaffCard extends StatelessWidget {
  const StaffCard({super.key, required this.tone, required this.child});
  final AzTwoTone tone;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AzSpace.lg),
    decoration: ShapeDecoration(
      color: tone.lowerCard,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(40)),
    ),
    child: child,
  );
}

class StaffPill extends StatelessWidget {
  const StaffPill({
    super.key,
    required this.label,
    required this.tone,
    required this.onTap,
    this.strong = false,
    this.busy = false,
  });

  final String label;
  final AzTwoTone tone;
  final VoidCallback? onTap;
  final bool strong;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    final ink = strong ? tone.lowerCard : c.textPrimary;
    return Opacity(
      opacity: onTap == null && !busy ? 0.45 : 1,
      child: Material(
        color: strong ? c.textPrimary : tone.lowerTrack,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: InkWell(
          customBorder: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: busy
                ? AzTurning(size: 16, color: ink)
                : Text(
                    label,
                    style: AzText.label.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A heading on the lower tone with an optional count.
class StaffHeading extends StatelessWidget {
  const StaffHeading({
    super.key,
    required this.title,
    required this.tone,
    this.count,
  });
  final String title;
  final AzTwoTone tone;
  final int? count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, AzSpace.lg, 4, AzSpace.sm),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: AzText.title.copyWith(color: tone.lower.textPrimary),
          ),
        ),
        if (count != null)
          Text(
            '$count',
            style: AzText.label.copyWith(color: tone.lowerSecondaryInk),
          ),
      ],
    ),
  );
}

/// A quiet line when a list is empty.
class StaffEmpty extends StatelessWidget {
  const StaffEmpty({super.key, required this.text, required this.tone});
  final String text;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) => StaffCard(
    tone: tone,
    child: Text(
      text,
      style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
    ),
  );
}

/// "Something is wrong with this room": the staff member's words and, if
/// they take one, a photo. It becomes a repair task for the room on the
/// housekeeping board. Returns true when it was sent.
Future<bool> showRoomProblemSheet(BuildContext context, StaffRoom room) async {
  final scope = ProviderScope.containerOf(context, listen: false);
  // The server takes a report from housekeeping or the front desk.
  final job = RoomJob.of(
    context,
    may: (a) => a.canKeepRooms || a.canRunFrontDesk,
  );
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (_) => UncontrolledProviderScope(
      container: scope,
      child: _ProblemSheet(room: room, job: job),
    ),
  );
  if (sent == true && context.mounted && job.changed == null) {
    showStaffNote(context, 'Sent. Room ${room.number} is on the repair list.');
  }
  return sent == true;
}

class _ProblemSheet extends ConsumerStatefulWidget {
  const _ProblemSheet({required this.room, required this.job});
  final StaffRoom room;
  final RoomJob job;

  @override
  ConsumerState<_ProblemSheet> createState() => _ProblemSheetState();
}

class _ProblemSheetState extends ConsumerState<_ProblemSheet> {
  final _note = TextEditingController();
  File? _photo;
  bool _checkBoard = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    try {
      final file = await ref.read(staffPhotoPickerProvider)();
      if (file != null && mounted) setState(() => _photo = file);
    } catch (_) {
      if (mounted) setState(() => _error = 'The camera did not open.');
    }
  }

  Future<void> _send() async {
    if (_busy || _checkBoard) return;
    final words = _note.text.trim();
    if (words.isEmpty) {
      setState(() => _error = 'Say what is wrong.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final job = widget.job;
    final route = ModalRoute.of(context);
    bool ready() {
      // Closing the sheet before anything was sent cancels it.
      if (!mounted || route?.isActive == false) return false;
      final changed = job.changed;
      if (changed == null) return true;
      setState(() {
        _busy = false;
        _error = '$changed Reopen the room to report this.';
      });
      return false;
    }

    if (!ready()) return;
    bool submitted = false;
    try {
      String? url;
      if (_photo != null) url = await job.service.uploadPhoto(_photo!);
      if (!ready()) return;
      submitted = true;
      final saved = await job.service.reportProblem(
        widget.room.id,
        note: words,
        photoUrl: url,
      );
      if (!mounted || route?.isActive == false) return;
      if (route?.isCurrent != true ||
          job.changed != null ||
          saved.room?.id != widget.room.id ||
          saved.id.trim().isEmpty ||
          saved.taskType != 'MAINTENANCE' ||
          saved.status != 'PENDING') {
        throw const FormatException('Room report not confirmed.');
      }
      closeStaffSheet(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _checkBoard =
              submitted &&
              !(e is ApiException && const {400, 422}.contains(e.statusCode));
          _error = _checkBoard
              ? 'Report not confirmed. Check the repair list before sending again.'
              : staffSaid(e, 'Check the details and try again.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Problem in room ${widget.room.number}', style: AzText.title),
          const SizedBox(height: 4),
          Text(
            'It goes on the repair list for the room.',
            style: AzText.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AzSpace.sm),
          TextField(
            key: const Key('problem-note'),
            readOnly: _busy || _checkBoard,
            controller: _note,
            autofocus: true,
            maxLength: 300,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'What is wrong? e.g. the AC is leaking',
            ),
          ),
          Row(
            children: [
              OutlinedButton.icon(
                key: const Key('problem-photo'),
                style: OutlinedButton.styleFrom(
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                onPressed: _busy || _checkBoard ? null : _takePhoto,
                icon: Icon(
                  _photo == null
                      ? HugeIconsStroke.camera01
                      : HugeIconsSolid.checkmarkCircle02,
                  size: 18,
                ),
                label: Text(_photo == null ? 'Add a photo' : 'Photo added'),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AzSpace.sm),
            Text(
              _error!,
              key: const Key('problem-error'),
              style: AzText.body.copyWith(color: scheme.error),
            ),
          ],
          const SizedBox(height: AzSpace.md),
          FilledButton(
            key: const Key('problem-send'),
            style: FilledButton.styleFrom(
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _busy
                ? null
                : _checkBoard
                ? () => closeStaffSheet(context, false)
                : _send,
            child: Text(
              _busy
                  ? 'Sending…'
                  : _checkBoard
                  ? 'Close'
                  : 'Send',
            ),
          ),
        ],
      ),
    );
  }
}

Widget stayActionSheet(BuildContext context, Color? accent, Widget child) {
  final base = Theme.of(context);
  final scheme = accent == null
      ? base.colorScheme
      : ColorScheme.fromSeed(seedColor: accent, brightness: base.brightness);
  return Theme(
    data: base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: scheme.primary,
        onPrimary: scheme.onPrimary,
      ),
    ),
    child: SafeArea(top: false, child: child),
  );
}
