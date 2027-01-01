import 'dart:async';
import 'dart:convert';

import 'package:azaman/business_news/stay_event_entry.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

final eventGuestProvider = Provider<String?>(
  (ref) => ref.watch(authProvider.select((auth) => auth.user?.id)),
);

class _Attendance {
  const _Attendance(this.going, this.attending, this.capacity);
  final bool going;
  final int attending;
  final int? capacity;

  static _Attendance parse(String body, String storyId, bool? requested) {
    final data = jsonDecode(body);
    if (data is Map &&
        data['success'] == true &&
        data['storyId'] == storyId &&
        data.containsKey('capacity')) {
      final going = data['going'];
      final count = data['attending'];
      final limit = data['capacity'];
      if (going is bool &&
          (requested == null || going == requested) &&
          count is int &&
          count >= (going ? 1 : 0) &&
          (limit == null ||
              (limit is int &&
                  limit > 0 &&
                  limit <= 100000 &&
                  count <= limit))) {
        return _Attendance(going, count, limit as int?);
      }
    }
    throw const FormatException('Missing RSVP confirmation');
  }
}

/// The viewer holds playback while this dialog is open. A lost write only
/// offers a read, so the next action is based on confirmed attendance.
class StayEventRsvp extends ConsumerStatefulWidget {
  const StayEventRsvp({super.key, required this.event});
  final ScheduledEventVenue event;

  @override
  ConsumerState<StayEventRsvp> createState() => _StayEventRsvpState();
}

class _StayEventRsvpState extends ConsumerState<StayEventRsvp> {
  late final String? _guest;
  Timer? _closing;
  Timer? _expiry;
  Timer? _end;
  bool _elapsed = false;
  bool get ended => _elapsed || !widget.event.endsAt.isAfter(DateTime.now());
  GuestEntry? _entry;
  String? _entryNotice;
  bool _busy = false;
  bool _changed = false;
  _Attendance? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _guest = ref.read(eventGuestProvider);
    final remaining = widget.event.startsAt.difference(DateTime.now());
    if (remaining > Duration.zero && remaining < const Duration(days: 20)) {
      _closing = Timer(remaining, () => setState(() {}));
    }
    final untilEnd = widget.event.endsAt.difference(DateTime.now());
    if (untilEnd > Duration.zero && untilEnd < const Duration(days: 20)) {
      _end = Timer(untilEnd, () {
        _expiry?.cancel();
        setState(() {
          _elapsed = true;
          _entry = null;
        });
      });
    }
    if (!ended && _guest != null && _guest.isNotEmpty) unawaited(_check());
  }

  @override
  void dispose() {
    _closing?.cancel();
    _end?.cancel();
    _expiry?.cancel();
    super.dispose();
  }

  bool get closed => !widget.event.startsAt.isAfter(DateTime.now());

  Future<void> _showEntry() async {
    if (ended ||
        _busy ||
        _changed ||
        !closed ||
        _status?.going != true ||
        ref.read(eventGuestProvider) != _guest) {
      return;
    }
    _expiry?.cancel();
    setState(() {
      _entry = null;
      _entryNotice = null;
      _busy = true;
    });
    GuestEntry? result;
    try {
      result = await GuestEntry.request(
        ref.read(apiClientProvider),
        widget.event,
      );
    } catch (_) {
      // Never retain an older code after an uncertain replacement.
    }
    if (!mounted ||
        ended ||
        _changed ||
        ref.read(eventGuestProvider) != _guest) {
      return;
    }
    setState(() {
      _busy = false;
      _entry = result;
      if (result == null) {
        _entryNotice =
            'Could not confirm entry. Check the event time and try again.';
      } else if (result.remaining case final remaining?) {
        _expiry = Timer(remaining, () {
          setState(() {
            _entry = null;
            _entryNotice = 'Code expired. Request a new one to check entry.';
          });
        });
      }
    });
  }

  Future<void> _check([bool? requested]) async {
    if (ended ||
        _busy ||
        _changed ||
        ref.read(eventGuestProvider) != _guest ||
        (requested != null && (closed || _status == null))) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final id = widget.event.storyId;
    final path = '/stories/${Uri.encodeComponent(id)}/rsvp';
    _Attendance? result;
    String? error;
    try {
      final api = ref.read(apiClientProvider);
      final reply = requested == null
          ? await api.get(path)
          : await api.put(path, {
              'going': requested,
              'expectedStartsAt': widget.event.startsAt
                  .toUtc()
                  .toIso8601String(),
              'expectedEndsAt': widget.event.endsAt.toUtc().toIso8601String(),
            });
      if (reply.statusCode != 200) {
        throw ApiException(
          statusCode: reply.statusCode,
          message: 'RSVP unavailable',
        );
      }
      result = _Attendance.parse(reply.body, id, requested);
    } catch (e) {
      final code = e is ApiException ? e.statusCode : null;
      error = switch (code) {
        409 =>
          'The event may have changed, closed or filled up. Reopen its poster to check the date.',
        404 => 'This event is no longer available.',
        401 || 403 => 'You cannot RSVP with this account.',
        _ =>
          requested == null
              ? 'Could not check your RSVP.'
              : 'Your change is unconfirmed. Check your RSVP before trying again.',
      };
    }
    if (!mounted ||
        ended ||
        _changed ||
        ref.read(eventGuestProvider) != _guest) {
      return;
    }
    setState(() {
      _busy = false;
      _status = result;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(eventGuestProvider, (_, next) {
      if (next != _guest) setState(() => _changed = true);
    });
    final valid = !_changed && (_guest?.isNotEmpty ?? false);
    final status = _status;
    final entry = _entry;
    final full =
        status != null && !status.going && status.attending == status.capacity;
    final format = DateFormat('d MMM yyyy, HH:mm', 'en_US');
    final from = format.format(widget.event.startsAt.toUtc());
    final to = format.format(widget.event.endsAt.toUtc());
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('RSVP', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.event.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                Text('${widget.event.name} · $from to $to GMT'),
                const SizedBox(height: 12),
                if (!valid)
                  const Text('Sign in and reopen this event.')
                else if (ended)
                  const Text('This event has ended.')
                else if (_busy)
                  const Text('Checking your RSVP…')
                else if (_error != null)
                  Text(_error!)
                else if (status != null) ...[
                  Text(
                    status.capacity == null
                        ? '${status.attending} going'
                        : '${status.attending} of ${status.capacity} places taken',
                  ),
                  Text(
                    status.going
                        ? 'You’re going.'
                        : 'You’re not on the guest list.',
                  ),
                  if (closed && status.going) ...[
                    if (entry?.admitted == true)
                      const Text('Your entry is confirmed.')
                    else if (entry?.pass case final pass?) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: QrImageView(
                          data: pass,
                          size: 204,
                          padding: const EdgeInsets.all(22),
                          backgroundColor: Colors.white,
                          semanticsLabel: 'Single-use event entry code',
                        ),
                      ),
                      Text(
                        'Show only at the door. Expires at ${DateFormat('HH:mm:ss', 'en_US').format(entry!.expiresAt!)} GMT.',
                      ),
                    ] else
                      Text(
                        _entryNotice ??
                            'Show a single-use QR code at the door.',
                      ),
                  ] else if (closed)
                    const Text('RSVPs have closed.')
                  else if (full)
                    const Text('This event is full.')
                  else if (status.going)
                    const Text(
                      'Reopen this RSVP when the event starts for your entry code.',
                    )
                  else
                    const Text('An RSVP is not an admission ticket.'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
              if (valid && !ended && !_busy)
                if (status == null || (full && !closed))
                  TextButton(
                    onPressed: () => _check(),
                    child: const Text('Check status'),
                  )
                else if (closed && status.going && entry?.admitted != true)
                  FilledButton(
                    onPressed: _showEntry,
                    child: Text(
                      entry == null
                          ? 'Show entry code'
                          : 'Check or replace code',
                    ),
                  )
                else if (!closed && !full)
                  FilledButton(
                    onPressed: () => _check(!status.going),
                    child: Text(
                      status.going ? 'Cancel RSVP' : 'Join guest list',
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
