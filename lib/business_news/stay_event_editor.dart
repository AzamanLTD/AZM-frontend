import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_news/stay_event_publish.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/captured_media.dart' show captureType;
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

bool mayPublishStayEvent(Hands? hands) =>
    hands != null &&
    hands.kind == 'HOSPITALITY' &&
    hands.can('marketing.publish');

/// A hotel can publish a public dated listing from News without navigating
/// through the personal story camera or the 24-hour advertisement flow.
class StayEventEditor extends ConsumerStatefulWidget {
  const StayEventEditor({
    super.key,
    required this.id,
    required this.tone,
    required this.look,
  });
  final String id;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  ConsumerState<StayEventEditor> createState() => _StayEventEditorState();
}

class _StayEventEditorState extends ConsumerState<StayEventEditor> {
  final _title = TextEditingController();
  final _venue = TextEditingController();
  final _capacity = TextEditingController();
  StoryUpload? _media;
  DateTime? _start;
  DateTime? _end;
  bool _open = false;
  bool _busy = false;
  bool _uncertain = false;
  String? _notice;

  @override
  void dispose() {
    _title.dispose();
    _venue.dispose();
    _capacity.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy || _uncertain) return;
    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickMedia(
        maxWidth: 2160,
        imageQuality: 92,
      );
      if (file == null || !mounted) return;
      final upload = await readStoryMedia(
        file,
        video: captureType(file)?.type == 'video',
      );
      if (mounted) {
        setState(() {
          _media = upload;
          _notice = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _notice = e is StoryPublishFailure
              ? e.message
              : 'Could not read this file.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _when(bool first) async {
    final now = DateTime.now().toUtc();
    final last = now.add(const Duration(days: 365));
    final value = (first ? _start : _end ?? _start) ?? now;
    final initial = value.isBefore(now) ? now : value;
    final day = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: last,
      currentDate: now,
      helpText: first ? 'Start date in Ghana' : 'End date in Ghana',
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: first ? 'Start time in Ghana' : 'End time in Ghana',
    );
    if (!mounted || time == null) return;
    final date = DateTime.utc(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (first) {
        _start = date;
        if (_end?.isAfter(date) == false) _end = null;
      } else {
        _end = date;
      }
      _notice = null;
    });
  }

  void _reset(String? message) {
    _title.clear();
    _venue.clear();
    _capacity.clear();
    setState(() {
      _open = false;
      _start = null;
      _end = null;
      _media = null;
      _uncertain = false;
      _notice = message;
    });
  }

  Future<void> _publish() async {
    if (_busy ||
        _uncertain ||
        _start == null ||
        _end == null ||
        _media == null) {
      return;
    }
    final hands = ref.read(handsProvider(widget.id)).asData?.value;
    if (!mayPublishStayEvent(hands)) {
      setState(() => _notice = 'Check your access before publishing.');
      return;
    }
    final draft = StayEventDraft(
      businessId: widget.id,
      title: _title.text,
      eventLocation: _venue.text,
      capacity: _capacity.text,
      start: _start!,
      end: _end!,
    );
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await draft.publish(ref.read(apiClientProvider), _media!);
      if (!mounted) return;
      ref.invalidate(stayEventStories(widget.id));
      ref.invalidate(upcomingEventHotels);
      _reset('Event published for ${hands!.businessName}.');
    } on StoryPublishFailure catch (e) {
      if (mounted && e.mayBePosted) {
        ref.invalidate(stayEventStories(widget.id));
        ref.invalidate(upcomingEventHotels);
      }
      if (mounted) {
        setState(() {
          _uncertain = e.mayBePosted;
          _notice = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final media = _media;
    final venueIssue = StayEventDraft.locationIssue(_venue.text);
    final capacityIssue = StayEventDraft.capacityIssue(_capacity.text);
    final hands = ref.watch(handsProvider(widget.id)).asData?.value;
    final user = ref.watch(authProvider.select((s) => s.user?.id));
    if (!mayPublishStayEvent(hands)) return const SizedBox.shrink();
    final format = DateFormat('d MMM yyyy, HH:mm', 'en_US');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_open)
          SettingsButton(
            key: const ValueKey('event-new'),
            look: look,
            label: 'Post an event',
            icon: HugeIconsStroke.calendarAdd01,
            onTap: () => setState(() {
              _open = true;
              _notice = null;
            }),
          )
        else ...[
          SettingsNote(
            'Public at ${hands!.businessName} from publication until the event ends. All times are in Ghana (GMT).',
            look: look,
          ),
          const SizedBox(height: 12),
          AbsorbPointer(
            absorbing: _busy || _uncertain,
            child: StepField(
              key: const ValueKey('event-title'),
              tone: widget.tone,
              look: look,
              controller: _title,
              label: 'Event name and details',
              lines: 3,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: 12),
          AbsorbPointer(
            absorbing: _busy || _uncertain,
            child: StepField(
              key: const ValueKey('event-location'),
              tone: widget.tone,
              look: look,
              controller: _venue,
              label: 'Room or venue (optional)',
              onChanged: () => setState(() {}),
            ),
          ),
          if (venueIssue != null) SettingsNote(venueIssue, look: look),
          const SizedBox(height: 12),
          AbsorbPointer(
            absorbing: _busy || _uncertain,
            child: StepField(
              key: const ValueKey('event-capacity'),
              tone: widget.tone,
              look: look,
              controller: _capacity,
              label: 'RSVP limit (optional)',
              keyboard: TextInputType.number,
              onChanged: () => setState(() {}),
            ),
          ),
          SettingsNote(
            capacityIssue ??
                'One RSVP per guest until the event starts. Leave blank for no limit.',
            look: look,
          ),
          if (media != null && media.type.type == 'image')
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Image.memory(
                media.bytes,
                height: 150,
                cacheWidth: 720,
                fit: BoxFit.contain,
                semanticLabel: 'Event poster',
                errorBuilder: (_, __, ___) =>
                    SettingsNote(media.name, look: look),
              ),
            ),
          const SizedBox(height: 10),
          SettingsButton(
            look: look,
            label: media == null
                ? 'Choose a poster or video'
                : 'Change ${media.type.type}',
            onTap: _busy || _uncertain ? null : _pick,
          ),
          if (media?.type.type == 'video')
            SettingsNote(media!.name, look: look),
          for (final first in [true, false]) ...[
            const SizedBox(height: 10),
            SettingsButton(
              look: look,
              label: first
                  ? (_start == null
                        ? 'Choose start'
                        : 'Starts ${format.format(_start!)}')
                  : (_end == null
                        ? 'Choose end'
                        : 'Ends ${format.format(_end!)}'),
              onTap: _busy || _uncertain ? null : () => _when(first),
            ),
          ],
          const SizedBox(height: 10),
          SettingsButton(
            key: const ValueKey('event-publish'),
            look: look,
            label: 'Publish event',
            solid: true,
            busy: _busy,
            onTap:
                _busy ||
                    _uncertain ||
                    user == null ||
                    _start == null ||
                    _end == null ||
                    _title.text.trim().isEmpty ||
                    venueIssue != null ||
                    capacityIssue != null ||
                    media == null
                ? null
                : _publish,
          ),
          const SizedBox(height: 10),
          SettingsButton(
            look: look,
            label: _uncertain ? 'Close' : 'Cancel',
            onTap: _busy ? null : () => _reset(null),
          ),
        ],
        if (_notice != null)
          Semantics(
            liveRegion: true,
            child: SettingsNote(_notice!, look: look),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}
