import 'dart:convert';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/services/api_client.dart';

bool isEventPass(Object? value) =>
    value is String && RegExp(r'^AZEVENT1\.[A-Za-z0-9_-]{43}$').hasMatch(value);

DateTime? _utc(Object? raw) =>
    raw is String && raw.endsWith('Z') ? DateTime.tryParse(raw) : null;

bool _matches(Json row, String hotel, String story, DateTime start) =>
    row['success'] == true &&
    row['businessProfileId'] == hotel &&
    row['storyId'] == story &&
    _utc(row['eventStartsAt']) == start.toUtc();

/// A replacement voids the previous code. The guest can also recover an
/// admission confirmation if the scanner lost its network response.
class GuestEntry {
  const GuestEntry._(this.pass, this.expiresAt, this.remaining);
  final Duration? remaining;

  final String? pass;
  final DateTime? expiresAt;
  bool get admitted => pass == null;

  static Future<GuestEntry> request(
    ApiClient api,
    ScheduledEventVenue event,
  ) async {
    final elapsed = Stopwatch()..start();
    final response = await api
        .post('/stories/${Uri.encodeComponent(event.storyId)}/entry-pass', {
          'businessProfileId': event.id,
          'expectedStartsAt': event.startsAt.toUtc().toIso8601String(),
        });
    final row = readMap(jsonDecode(response.body));
    if (response.statusCode != 200 ||
        !_matches(row, event.id, event.storyId, event.startsAt)) {
      throw const FormatException('Missing event confirmation');
    }
    final admitted = _utc(row['admittedAt']);
    final pass = row['pass'];
    if (admitted != null &&
        !admitted.isBefore(event.startsAt) &&
        admitted.isBefore(event.endsAt) &&
        pass == null) {
      return const GuestEntry._(null, null, null);
    }
    final expires = _utc(row['expiresAt']);
    // Measure the server's validity window independently of device clock drift.
    // Deduct the whole round trip so an expired pass is never kept on screen.
    final issued = _utc(row['issuedAt']);
    final lifetime = issued == null ? null : expires?.difference(issued);
    if (row['admittedAt'] != null ||
        !isEventPass(pass) ||
        expires == null ||
        lifetime == null ||
        issued == null ||
        issued.isBefore(event.startsAt) ||
        expires.isAfter(event.endsAt) ||
        lifetime <= elapsed.elapsed ||
        lifetime > const Duration(minutes: 2)) {
      throw const FormatException('Invalid event pass');
    }
    return GuestEntry._(pass as String, expires, lifetime - elapsed.elapsed);
  }
}

class EventAttendance {
  const EventAttendance._(
    this.id,
    this.hotel,
    this.title,
    this.location,
    this.start,
    this.end,
    this.going,
    this.admitted,
    this.asOf,
    this._elapsed,
  );

  final int id;
  final String hotel;
  final String title;
  final String? location;

  // Put the room first so a long caption cannot hide the door on a phone.
  String get doorLabel => location == null ? title : '$location · $title';
  final DateTime start;
  final DateTime end;
  final int going;
  final int admitted;
  final DateTime asOf;
  final Stopwatch _elapsed;

  int get unscanned => going - admitted;
  bool get endedAtRead => !end.isAfter(asOf);

  // Only a server read after closing can supply final totals. Until then,
  // allow scans for at most the server's remaining window, deducting the
  // entire report request so a slow read cannot extend admission.
  Duration get remaining => end.difference(asOf) - _elapsed.elapsed;
  bool get open => remaining > Duration.zero;

  static Future<List<EventAttendance>> load(ApiClient api, String hotel) async {
    final elapsed = Stopwatch()..start();
    final result = await BusinessApi(api, hotel).read(
      '/stories/events/attendance?businessProfileId=${Uri.encodeQueryComponent(hotel)}',
    );
    final rows = result['events'];
    final asOf = _utc(result['asOf']);
    if (result['success'] != true || rows is! List || asOf == null) {
      throw const FormatException('Missing attendance report');
    }
    final seen = <int>{};
    final events = <EventAttendance>[];
    for (final item in rows) {
      final row = readMap(item);
      final id = row['id'];
      final start = _utc(row['eventStartsAt']);
      final end = _utc(row['eventEndsAt']);
      final going = row['attending'];
      final admitted = row['admitted'];
      final caption = row['caption'];
      final location = row['eventLocation'];
      if (location != null &&
          (location is! String ||
              location.length > 120 ||
              location.contains(RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]')))) {
        throw const FormatException('Invalid event location');
      }
      final room = (location as String?)?.trim();
      if (id is! int ||
          id <= 0 ||
          !seen.add(id) ||
          row['businessProfileId'] != hotel ||
          caption is! String ||
          start == null ||
          start.isAfter(asOf) ||
          end == null ||
          !end.isAfter(start) ||
          going is! int ||
          admitted is! int ||
          admitted < 0 ||
          admitted > going) {
        throw const FormatException('Invalid attendance report');
      }
      final title = caption
          .replaceAll(
            RegExp(r'(^|\s)#event(?=\s|$)', caseSensitive: false),
            ' ',
          )
          .trim();
      events.add(
        EventAttendance._(
          id,
          hotel,
          title.isEmpty ? 'Hotel event' : title,
          room == null || room.isEmpty ? null : room,
          start,
          end,
          going,
          admitted,
          asOf,
          elapsed,
        ),
      );
    }
    return events..sort(
      (a, b) => a.endedAtRead == b.endedAtRead
          ? b.start.compareTo(a.start)
          : a.endedAtRead
          ? 1
          : -1,
    );
  }

  Future<void> admit(ApiClient api, String pass) async {
    if (!open || !isEventPass(pass)) {
      throw const FormatException('Check the event and code');
    }
    final result = await BusinessApi(api, hotel).post('/stories/$id/admit', {
      'businessProfileId': hotel,
      'expectedStartsAt': start.toIso8601String(),
      'pass': pass,
    });
    final time = _utc(result['admittedAt']);
    if (!_matches(result, hotel, '$id', start) ||
        time == null ||
        time.isBefore(start) ||
        !time.isBefore(end)) {
      throw const FormatException('Missing admission confirmation');
    }
  }
}
