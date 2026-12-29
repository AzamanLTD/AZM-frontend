import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';

/// Only future scheduled events for this hotel are editable. RSVP numbers
/// reflect intentions to attend, never admissions or paid tickets.
class HotelEvent {
  HotelEvent._(
    this.id,
    this.hotel,
    this.title,
    this.start,
    this.end,
    this.location,
    this.capacity,
    this.going,
  );

  final int id;
  final String hotel;
  final String title;
  final DateTime start;
  final DateTime end;
  final String? location;
  final int? capacity;
  final int going;

  static DateTime? _utc(Object? raw) =>
      raw is String && raw.endsWith('Z') ? DateTime.tryParse(raw) : null;

  static Future<List<HotelEvent>> upcoming(ApiClient api, String hotel) async {
    final reply = await BusinessApi(api, hotel).read(
      '/stories/events/manage?businessProfileId=${Uri.encodeQueryComponent(hotel)}',
    );
    final rows = reply['events'];
    if (reply['success'] != true || rows is! List) {
      throw const FormatException('Missing events');
    }
    final seen = <int>{};
    final events = <HotelEvent>[];
    for (final row in rows) {
      final event = readMap(row);
      final id = event['id'];
      final start = _utc(event['eventStartsAt']);
      final end = _utc(event['eventEndsAt']);
      final going = event['attending'];
      final limit = event['eventCapacity'];
      final title = event['caption'];
      if (id is! int ||
          id <= 0 ||
          !seen.add(id) ||
          event['businessProfileId'] != hotel ||
          title is! String ||
          start == null ||
          end == null ||
          !end.isAfter(start) ||
          going is! int ||
          going < 0 ||
          !event.containsKey('eventCapacity') ||
          (limit != null && (limit is! int || limit < 1 || limit < going))) {
        throw const FormatException('Check the event list again');
      }
      if (!start.isAfter(DateTime.now())) continue;
      final label = title
          .replaceAll(
            RegExp(r'(^|\s)#event(?=\s|$)', caseSensitive: false),
            ' ',
          )
          .trim();
      events.add(
        HotelEvent._(
          id,
          hotel,
          label.isEmpty ? 'Hotel event' : label,
          start,
          end,
          readText(event['eventLocation']),
          limit as int?,
          going,
        ),
      );
    }
    return events..sort((a, b) => a.start.compareTo(b.start));
  }

  Future<void> change(
    ApiClient api, {
    required bool cancel,
    DateTime? from,
    DateTime? to,
  }) async {
    final now = DateTime.now().toUtc();
    if (!start.isAfter(now) ||
        (!cancel &&
            (from == null ||
                to == null ||
                !from.isAfter(now) ||
                !to.isAfter(from) ||
                to.isAfter(now.add(const Duration(days: 365))) ||
                (from.isAtSameMomentAs(start) && to.isAtSameMomentAs(end))))) {
      throw const FormatException('Choose a new future time');
    }
    final a = (cancel ? start : from!).toUtc();
    final b = (cancel ? end : to!).toUtc();
    final result = await BusinessApi(api, hotel).put('/stories/$id/schedule', {
      'businessProfileId': hotel,
      'expectedStartsAt': start.toIso8601String(),
      'expectedEndsAt': end.toIso8601String(),
      if (cancel)
        'cancel': true
      else ...{
        'eventStartsAt': a.toIso8601String(),
        'eventEndsAt': b.toIso8601String(),
      },
    });
    if (result['success'] != true ||
        result['storyId'] != '$id' ||
        result['cancelled'] != cancel ||
        _utc(result['eventStartsAt']) != a ||
        _utc(result['eventEndsAt']) != b) {
      throw const FormatException('Missing schedule confirmation');
    }
  }
}
