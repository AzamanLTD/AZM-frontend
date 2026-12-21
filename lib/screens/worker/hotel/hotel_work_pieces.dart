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
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The server's own words when it gave some, else [fallback].
String staffSaid(Object e, String fallback) =>
    e is ApiException && e.message.isNotEmpty ? e.message : fallback;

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
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: aboveWorkNav ? SnackBarBehavior.floating : null,
        margin: aboveWorkNav
            ? EdgeInsets.fromLTRB(
                16,
                0,
                16,
                82 + MediaQuery.paddingOf(context).bottom,
              )
            : null,
      ),
    );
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
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: ink,
                    ),
                  )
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
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (_) => UncontrolledProviderScope(
      container: scope,
      child: _ProblemSheet(room: room),
    ),
  );
  if (sent == true && context.mounted) {
    showStaffNote(context, 'Sent. Room ${room.number} is on the repair list.');
  }
  return sent == true;
}

class _ProblemSheet extends ConsumerStatefulWidget {
  const _ProblemSheet({required this.room});
  final StaffRoom room;

  @override
  ConsumerState<_ProblemSheet> createState() => _ProblemSheetState();
}

class _ProblemSheetState extends ConsumerState<_ProblemSheet> {
  final _note = TextEditingController();
  File? _photo;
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
    final words = _note.text.trim();
    if (words.isEmpty) {
      setState(() => _error = 'Say what is wrong.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final service = ref.read(hotelStaffServiceProvider);
    try {
      String? url;
      if (_photo != null) url = await service.uploadPhoto(_photo!);
      await service.reportProblem(widget.room.id, note: words, photoUrl: url);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = staffSaid(e, 'It did not send. Try again.');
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
                onPressed: _busy ? null : _takePhoto,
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
            onPressed: _busy ? null : _send,
            child: Text(_busy ? 'Sending…' : 'Send'),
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
