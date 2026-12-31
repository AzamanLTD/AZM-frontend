import 'dart:async';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_news/stay_event_entry.dart';
import 'package:azaman/business_news/stay_event_publish.dart';
import 'package:azaman/business_news/stay_event_schedule.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/captured_media.dart' show captureType;
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/shop/till_scan_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

final eventScannerProvider = Provider((ref) => scanAtTill);

bool mayPublishStayEvent(Hands? hands) =>
    hands != null &&
    hands.kind == 'HOSPITALITY' &&
    hands.can('marketing.publish');

bool mayAdmitStayEvent(Hands? hands) =>
    hands != null &&
    hands.kind == 'HOSPITALITY' &&
    hands.can('hotel.events.admit');

/// A hotel can publish a public dated listing from News without navigating
/// through the personal story camera or the 24-hour advertisement flow.
class StayEventEditor extends ConsumerStatefulWidget {
  const StayEventEditor({
    super.key,
    required this.id,
    required this.tone,
    required this.look,
    this.entryOnly = false,
  });
  final bool entryOnly;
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
  List<HotelEvent>? _events;
  HotelEvent? _selected;
  bool _manage = false;
  bool _attendance = false;
  List<EventAttendance>? _report;
  final _windows = <EventAttendance, Timer>{};
  int? _scanned;
  bool _cancel = false;
  StoryUpload? _media;
  DateTime? _start;
  DateTime? _end;
  bool _open = false;
  bool _busy = false;
  bool _uncertain = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (widget.entryOnly) {
      _attendance = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final account = ref.read(authProvider).user?.id;
        if (account != null && account.isNotEmpty) _readAttendance(account);
      });
    }
  }

  @override
  void dispose() {
    _replaceReport(null);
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

  bool _allowed(String account) =>
      mounted &&
      ref.read(authProvider).user?.id == account &&
      mayPublishStayEvent(ref.read(handsProvider(widget.id)).asData?.value);

  bool _allowedAtDoor(String account) {
    if (!mounted ||
        account.isEmpty ||
        ref.read(authProvider).user?.id != account) {
      return false;
    }
    final access = ref.read(handsProvider(widget.id));
    return !access.isLoading &&
        !access.hasError &&
        mayAdmitStayEvent(access.asData?.value);
  }

  // Each live row closes independently. A refresh replaces the rows and
  // their timers together, so an older deadline cannot close a new report.
  void _replaceReport(List<EventAttendance>? events) {
    for (final timer in _windows.values) {
      timer.cancel();
    }
    _windows.clear();
    _report = events;
    if (events == null) return;
    for (final event in events) {
      final remaining = event.remaining;
      if (remaining <= Duration.zero) continue;
      _windows[event] = Timer(remaining, () {
        setState(() {
          _windows.remove(event);
          if (!_busy && _scanned == event.id) {
            _scanned = null;
            _notice = null;
          }
        });
      });
    }
  }

  bool _canScan(EventAttendance event) =>
      _windows[event]?.isActive == true && event.open;

  Future<void> _readAttendance(String account) async {
    if (_busy || !_allowedAtDoor(account)) return;
    setState(() {
      _attendance = true;
      _busy = true;
      _notice = null;
      _scanned = null;
      _replaceReport(null);
    });
    try {
      final events = await EventAttendance.load(
        ref.read(apiClientProvider),
        widget.id,
      );
      if (_allowedAtDoor(account)) setState(() => _replaceReport(events));
    } catch (_) {
      if (_allowedAtDoor(account)) {
        setState(
          () => _notice =
              'Could not read attendance. Check your access and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan(String account, EventAttendance event) async {
    if (_busy ||
        !_allowedAtDoor(account) ||
        !_canScan(event) ||
        event.hotel != widget.id) {
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
      _scanned = event.id;
    });
    try {
      final pass = await ref.read(eventScannerProvider)(
        context,
        title: event.doorLabel,
      );
      if (pass == null || !_allowedAtDoor(account) || !_canScan(event)) return;
      if (!isEventPass(pass)) {
        setState(() => _notice = 'This is not an event entry code.');
        return;
      }
      final api = ref.read(apiClientProvider);
      await event.admit(api, pass);
      if (!_allowedAtDoor(account)) return;
      setState(
        () => _notice = event.location == null
            ? 'Entry confirmed for one guest.'
            : 'Entry confirmed for one guest at ${event.location}.',
      );
      try {
        final events = await EventAttendance.load(api, widget.id);
        if (_allowedAtDoor(account)) {
          setState(() {
            _replaceReport(events);
            if (!events.any((e) => e.id == event.id)) _scanned = null;
          });
        }
      } catch (_) {
        if (_allowedAtDoor(account)) {
          setState(() {
            _replaceReport(null);
            _scanned = null;
            _notice =
                'Entry confirmed for one guest. Refresh to see attendance.';
          });
        }
      }
    } catch (error) {
      if (!_allowedAtDoor(account)) return;
      if (error is ApiException && error.statusCode == 403) {
        setState(() {
          _scanned = null;
          _replaceReport(null);
          _notice = 'You cannot admit guests for this hotel.';
        });
        return;
      }
      if (error is ApiException && error.code == 'ENTRY_CLOSED') {
        setState(() => _windows.remove(event)?.cancel());
        return;
      }
      setState(
        () => _notice = switch (error is ApiException
            ? error.statusCode
            : null) {
          409 =>
            'Entry refused. Check the event and ask the guest to refresh their code.',
          _ =>
            'Entry unconfirmed. Ask the guest to check their entry status before trying again.',
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _attendanceControls(String account, DateFormat format) {
    final look = widget.look;
    return [
      SettingsNote(
        'Live events and recent attendance · Ghana time (GMT)',
        look: look,
      ),
      if (_report?.firstOrNull case final first?)
        SettingsNote(
          'Counts as of ${format.format(first.asOf)} GMT',
          look: look,
        ),
      if (_report?.isEmpty == true)
        SettingsNote('No live events or attendance reports.', look: look),
      for (final event in _report ?? const <EventAttendance>[]) ...[
        const SizedBox(height: 12),
        SettingsNote(
          '${event.doorLabel}\n${format.format(event.start)} to ${format.format(event.end)}'
          '\n${event.going} RSVPs · ${event.admitted} admitted'
          '${event.endedAtRead ? ' · Ended' : ''}'
          '\nRSVPs without a check-in · ${event.unscanned}',
          look: look,
        ),
        if (_canScan(event))
          SettingsButton(
            key: ValueKey('event-scan-${event.id}'),
            look: look,
            label: 'Scan to admit one guest',
            busy: _busy && _scanned == event.id,
            onTap: _busy ? null : () => _scan(account, event),
          )
        else if (!event.endedAtRead)
          SettingsNote(
            'Scanning paused. Refresh attendance to check the final counts.',
            look: look,
          ),
        if (_notice != null && _scanned == event.id)
          Semantics(
            liveRegion: true,
            child: SettingsNote(_notice!, look: look),
          ),
      ],
      const SizedBox(height: 10),
      SettingsButton(
        key: const ValueKey('attendance-refresh'),
        look: look,
        label: 'Refresh attendance',
        busy: _busy && _scanned == null,
        onTap: _busy ? null : () => _readAttendance(account),
      ),
      const SizedBox(height: 10),
      if (!widget.entryOnly)
        SettingsButton(
          look: look,
          label: 'Back',
          onTap: _busy
              ? null
              : () => setState(() {
                  _attendance = false;
                  _scanned = null;
                  _notice = null;
                  _replaceReport(null);
                }),
        ),
    ];
  }

  Future<void> _loadSchedule(String account) async {
    if (_busy || !_allowed(account)) return;
    setState(() {
      _manage = true;
      _busy = true;
      _notice = null;
      _events = null;
    });
    try {
      final events = await HotelEvent.upcoming(
        ref.read(apiClientProvider),
        widget.id,
      );
      if (_allowed(account)) setState(() => _events = events);
    } catch (_) {
      if (_allowed(account)) {
        setState(
          () => _notice =
              'Could not read upcoming events. Check your access and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveSchedule(String account, HotelEvent event) async {
    if (_busy ||
        !_allowed(account) ||
        _selected != event ||
        widget.id != event.hotel) {
      return;
    }
    setState(() => _busy = true);
    String message;
    try {
      await event.change(
        ref.read(apiClientProvider),
        cancel: _cancel,
        from: _start,
        to: _end,
      );
      message = _cancel ? 'Event cancelled.' : 'Event dates updated.';
    } catch (e) {
      message = switch (e is ApiException ? e.statusCode : null) {
        403 => 'You cannot change events for this hotel.',
        404 || 409 =>
          'This event changed or is no longer available. Check the schedule again.',
        _ =>
          'Could not confirm the change. Check the schedule before trying again.',
      };
    }
    if (!_allowed(account)) return;
    ref.invalidate(stayEventStories(widget.id));
    ref.invalidate(upcomingEventHotels);
    setState(() {
      _busy = false;
      _selected = null;
      _events = null;
      _cancel = false;
      _start = _end = null;
      _notice = message;
    });
  }

  List<Widget> _schedule(String account, DateFormat format) {
    final look = widget.look;
    final events = _events;
    final selected = _selected;
    final now = DateTime.now().toUtc();
    final valid =
        selected != null &&
        selected.start.isAfter(now) &&
        (_cancel ||
            (_start != null &&
                _end != null &&
                _start!.isAfter(now) &&
                _end!.isAfter(_start!) &&
                !_end!.isAfter(now.add(const Duration(days: 365))) &&
                (_start != selected.start || _end != selected.end)));
    return [
      SettingsNote('Upcoming events · Ghana time (GMT)', look: look),
      if (selected == null) ...[
        if (events != null && events.isEmpty)
          SettingsNote('No upcoming events.', look: look),
        for (final item in events ?? const <HotelEvent>[]) ...[
          const SizedBox(height: 12),
          SettingsNote(
            '${item.title}\n${format.format(item.start)} to ${format.format(item.end)}'
            '${item.location == null ? '' : '\n${item.location}'}'
            '\n${item.going}${item.capacity == null ? '' : ' of ${item.capacity}'} going',
            look: look,
          ),
          SettingsButton(
            key: ValueKey('event-edit-${item.id}'),
            look: look,
            label: 'Manage event',
            onTap: _busy
                ? null
                : () => setState(() {
                    _selected = item;
                    _start = item.start;
                    _end = item.end;
                    _notice = null;
                  }),
          ),
        ],
        const SizedBox(height: 10),
        SettingsButton(
          key: const ValueKey('events-refresh'),
          look: look,
          label: 'Refresh schedule',
          busy: _busy,
          onTap: _busy ? null : () => _loadSchedule(account),
        ),
      ] else ...[
        SettingsNote(
          '${selected.title}\n${format.format(selected.start)} to ${format.format(selected.end)}'
          '\n${selected.going} going. Guests who RSVP receive an in-app notice of changes.',
          look: look,
        ),
        if (!_cancel) ...[
          for (final first in [true, false]) ...[
            const SizedBox(height: 10),
            SettingsButton(
              look: look,
              label: first
                  ? 'Starts ${format.format(_start!)}'
                  : _end == null
                  ? 'Choose end'
                  : 'Ends ${format.format(_end!)}',
              onTap: _busy ? null : () => _when(first),
            ),
          ],
          if ((_start != selected.start || _end != selected.end) && !valid)
            SettingsNote(
              'Choose a future start and a later end within 365 days.',
              look: look,
            ),
          const SizedBox(height: 10),
          SettingsButton(
            key: const ValueKey('event-cancel'),
            look: look,
            label: 'Cancel event',
            onTap: _busy ? null : () => setState(() => _cancel = true),
          ),
        ] else
          SettingsNote(
            'Cancel this event and remove its public post? This cannot be undone.',
            look: look,
          ),
        const SizedBox(height: 10),
        SettingsButton(
          key: const ValueKey('event-change'),
          look: look,
          label: _cancel ? 'Confirm cancellation' : 'Save new dates',
          solid: true,
          busy: _busy,
          onTap: _busy || !valid
              ? null
              : () => _saveSchedule(account, selected),
        ),
      ],
      const SizedBox(height: 10),
      SettingsButton(
        look: look,
        label: _cancel ? 'Keep event' : 'Back',
        onTap: _busy
            ? null
            : () => setState(() {
                if (_cancel) {
                  _cancel = false;
                  return;
                }
                if (_selected == null) {
                  _manage = false;
                  _events = null;
                }
                _selected = null;
                _start = _end = null;
                _notice = null;
              }),
      ),
    ];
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
    final canAdmit = mayAdmitStayEvent(hands);
    if (widget.entryOnly
        ? !canAdmit || user == null || user.isEmpty
        : !mayPublishStayEvent(hands)) {
      return const SizedBox.shrink();
    }
    final format = DateFormat('d MMM yyyy, HH:mm', 'en_US');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if ((widget.entryOnly || _attendance) && canAdmit && user != null)
          ..._attendanceControls(user, format)
        else if (_manage && user != null)
          ..._schedule(user, format)
        else if (!_open) ...[
          SettingsButton(
            key: const ValueKey('event-new'),
            look: look,
            label: 'Post an event',
            icon: HugeIconsStroke.calendarAdd01,
            onTap: () => setState(() {
              _open = true;
              _notice = null;
            }),
          ),
          if (user != null && user.isNotEmpty) ...[
            const SizedBox(height: 10),
            SettingsButton(
              key: const ValueKey('events-manage'),
              look: look,
              label: 'Manage upcoming events',
              onTap: _busy ? null : () => _loadSchedule(user),
            ),
            if (canAdmit) ...[
              const SizedBox(height: 10),
              SettingsButton(
                key: const ValueKey('event-attendance'),
                look: look,
                label: 'Scan entry codes and view attendance',
                onTap: _busy ? null : () => _readAttendance(user),
              ),
            ],
          ],
        ] else ...[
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
        if (_notice != null && _scanned == null)
          Semantics(
            liveRegion: true,
            child: SettingsNote(_notice!, look: look),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}
