import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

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
    if (_guest != null && _guest.isNotEmpty) unawaited(_check());
  }

  @override
  void dispose() {
    _closing?.cancel();
    super.dispose();
  }

  bool get closed => !widget.event.startsAt.isAfter(DateTime.now());

  Future<void> _check([bool? requested]) async {
    if (_busy ||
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
    if (!mounted || _changed || ref.read(eventGuestProvider) != _guest) return;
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
    final full =
        status != null && !status.going && status.attending == status.capacity;
    final date = DateFormat(
      'd MMM yyyy, HH:mm',
      'en_US',
    ).format(widget.event.startsAt.toUtc());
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
                Text('${widget.event.name} · $date GMT'),
                const SizedBox(height: 12),
                if (!valid)
                  const Text('Sign in and reopen this event.')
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
                  if (closed)
                    const Text('RSVPs have closed.')
                  else if (full)
                    const Text('This event is full.')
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
              if (valid && !_busy && !full)
                if (status == null)
                  TextButton(
                    onPressed: () => _check(),
                    child: const Text('Check status'),
                  )
                else if (!closed)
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
