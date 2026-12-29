// lib/work/fuel/fuel_station_data.dart
// =============================================================================
// The stations of a fuel business, as the real server knows them.
//
//   GET /business/locations          the member's own business, named by the
//                                    x-azaman-business header; locations.manage.
//                                    Includes stations hidden from customers,
//                                    but no holiday hours.
//   GET /business/:bizId/locations   public; active stations with holiday hours
//                                    for the next 30 days. Any member can read
//                                    it, whatever their rights.
//
// Each station may carry `fuel`, what its people say it has (models/
// fuel_board.dart). Staff record manual meter readings separately through
// business_fuel/fuel_readings.dart. Location details describe neither tank
// quantities nor sales.
//
// Hours are Ghana time (Africa/Accra, UTC+0 all year). A figure the server did
// not send stays unknown, and "open now" is claimed only when today's hours,
// holiday hours included, are known.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';

const List<String> kStationDays = [
  'mon',
  'tue',
  'wed',
  'thu',
  'fri',
  'sat',
  'sun',
];

/// One day's hours: closed, a window in minutes from midnight, or unknown.
class StationHours {
  const StationHours._({this.closed = false, this.open, this.close});

  static const unknown = StationHours._();
  static const shut = StationHours._(closed: true);

  final bool closed;
  final int? open;
  final int? close;

  bool get known => closed || open != null;

  /// The window runs past midnight into the next day.
  bool get overnight => open != null && close! < open!;

  /// "08:00-22:00" or "closed", as the business portal saves them.
  factory StationHours.parse(Object? raw) {
    if (raw is! String) return unknown;
    final text = raw.trim().toLowerCase();
    if (text == 'closed') return shut;
    final parts = text.split('-');
    return parts.length == 2
        ? StationHours.between(parts[0], parts[1])
        : unknown;
  }

  factory StationHours.between(Object? from, Object? to) {
    final open = _minutes(from), close = _minutes(to);
    return open == null || open == 1440 || close == null || open == close
        ? unknown
        : StationHours._(open: open, close: close);
  }

  String get text {
    if (closed) return 'Closed';
    if (open == null) return '—';
    if (open == 0 && close == 1440) return '24 hours';
    return '${stationTime(open!)} to ${stationTime(close!)}';
  }

  static int? _minutes(Object? raw) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('$raw'.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
    if (min > 59 || h > 24 || (h == 24 && min > 0)) return null;
    return h * 60 + min;
  }
}

/// 08:00, from minutes after midnight.
String stationTime(int minutes) {
  final m = minutes % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:'
      '${(m % 60).toString().padLeft(2, '0')}';
}

/// A holiday or special day at one station.
class StationSpecialDay {
  const StationSpecialDay(this.date, this.hours);

  /// YYYY-MM-DD.
  final String date;
  final StationHours hours;

  static StationSpecialDay? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final date = '${raw['date']}';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        DateTime.tryParse(
              '${date}T00:00:00Z',
            )?.toIso8601String().substring(0, 10) !=
            date) {
      return null;
    }
    return StationSpecialDay(
      date,
      raw['isClosed'] == true
          ? StationHours.shut
          : StationHours.between(raw['openTime'], raw['closeTime']),
    );
  }

  /// "Fri 25 Dec".
  String get label {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final d = DateTime.parse(date);
    return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';
  }
}

/// Whether a station is open; `open` is null when that is not known.
typedef StationStatus = ({bool? open, String text});

class StationDetails {
  const StationDetails(this.place, this.specialDays, {this.previous});

  /// Used only to resolve an opening across midnight, never listed as upcoming.
  final StationSpecialDay? previous;

  final BusinessLocation place;

  /// Null when the holiday hours are not known. Empty means none are set.
  final List<StationSpecialDay>? specialDays;

  bool get hasWeek => kStationDays.any((d) => usual(d).known);

  StationHours usual(String day) =>
      StationHours.parse(place.operatingHours?[day]);

  /// The street, town and region, without repeating one inside another.
  String get address {
    final parts = <String>[];
    for (final raw in [place.address, place.city, place.region]) {
      final part = raw?.trim() ?? '';
      if (part.isEmpty) continue;
      final low = part.toLowerCase();
      if (parts.any((p) => p.toLowerCase().contains(low))) continue;
      parts.add(part);
    }
    return parts.join(', ');
  }

  /// The number to dial, or null when there is none that can be dialled.
  Uri? get dial {
    final raw = place.phoneNumber?.trim() ?? '';
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 3) return null;
    return Uri(scheme: 'tel', path: '${raw.startsWith('+') ? '+' : ''}$digits');
  }

  /// The holiday hours set for the Ghana day of [t], or null.
  StationHours? _specialOn(DateTime t) {
    final date = t.toIso8601String().substring(0, 10);
    for (final s in specialDays ?? const <StationSpecialDay>[]) {
      if (s.date == date) return s.hours;
    }
    return null;
  }

  /// [current] is false when the last refresh failed: the hours may have
  /// changed since, so they still show but nothing is claimed from them.
  StationStatus statusAt(DateTime now, {bool current = true}) {
    if ((place.country ?? 'GH').toUpperCase() != 'GH') {
      // Which day it is there is not known, so no day's hours are "today's".
      return (open: null, text: 'Hours are in the station’s own time zone');
    }
    final t = now.toUtc();
    final special = _specialOn(t);
    final today = special ?? usual(kStationDays[t.weekday - 1]);
    final minute = t.hour * 60 + t.minute;

    // A page opened before midnight already has yesterday in its calendar.
    // A fresh page gets that exception separately from the public endpoint.
    final yesterday = t.subtract(const Duration(days: 1));
    final lastSpecial =
        _specialOn(yesterday) ??
        (previous?.date == yesterday.toIso8601String().substring(0, 10)
            ? previous?.hours
            : null);
    final last = lastSpecial ?? usual(kStationDays[(t.weekday + 5) % 7]);
    if (last.overnight && minute < last.close!) {
      final until = stationTime(last.close!);
      return lastSpecial != null && current
          ? (open: true, text: 'Open now, closes $until')
          : (open: null, text: 'Usually open until $until');
    }
    if (specialDays == null) {
      return (open: null, text: 'Usual hours today: ${today.text}');
    }
    if (!current) {
      return (open: null, text: 'Hours today: ${today.text}');
    }
    if (today.closed) return (open: false, text: 'Closed today');
    // The same opening and closing time could mean all day or not at all.
    if (!today.known || today.open == today.close) {
      return (open: null, text: 'Hours today: ${today.text}');
    }
    if (minute < today.open!) {
      return (
        open: false,
        text: 'Closed now, opens ${stationTime(today.open!)}',
      );
    }
    if (!today.overnight && minute >= today.close!) {
      return (open: false, text: 'Closed now');
    }
    return (
      open: true,
      text: today.open == 0 && today.close == 1440
          ? 'Open now, 24 hours'
          : 'Open now, closes ${stationTime(today.close!)}',
    );
  }
}

/// Which business to read, and whether its hidden stations may be read too.
typedef StationsKey = ({String businessId, String bizId, bool manage});

class StationReader {
  const StationReader(this._api);
  final ApiClient _api;

  Future<List<StationDetails>> read(StationsKey key) async {
    if (!key.manage) return _public(key.bizId);

    final rows = _rows(
      (await _api.get(
        '/business/locations',
        headers: workplaceHeaders(key.businessId),
      )).body,
    );
    // Another workplace's stations must never show under this one's name.
    if (rows.any((r) => r['businessProfileId'] != key.businessId)) {
      throw const FormatException('Stations of another workplace');
    }
    var open = const <StationDetails>[];
    if (rows.any((r) => r['isActive'] != false)) {
      try {
        open = await _public(key.bizId);
      } catch (_) {
        // The stations still show; their holiday hours read as not known.
      }
    }
    final special = {for (final s in open) s.place.id: s};
    return [
      for (final r in rows)
        StationDetails(
          BusinessLocation.fromJson(r),
          special[r['id']]?.specialDays,
          previous: special[r['id']]?.previous,
        ),
    ];
  }

  Future<List<StationDetails>> _public(String bizId) async {
    if (bizId.isEmpty) throw const FormatException('No business ID');
    final res = await _api.get(
      '/business/${Uri.encodeComponent(bizId)}/locations?includePreviousDay=1',
      requireAuth: false,
    );
    return [
      for (final r in _rows(res.body))
        StationDetails(
          BusinessLocation.fromJson(r),
          _specialDays(r['upcomingHoursExceptions']),
          previous: StationSpecialDay.tryParse(r['previousHoursException']),
        ),
    ];
  }

  /// One unreadable day makes the whole list unknown: it could be today.
  List<StationSpecialDay>? _specialDays(Object? raw) {
    if (raw is! List) return null;
    final days = raw.map(StationSpecialDay.tryParse).nonNulls.toList();
    return days.length == raw.length &&
            days.map((d) => d.date).toSet().length == days.length
        ? days
        : null;
  }

  List<Map<String, dynamic>> _rows(String raw) {
    const unreadable = FormatException('Unreadable stations');
    final body = jsonDecode(raw);
    if (body is! Map || body['success'] != true || body['locations'] is! List) {
      throw unreadable;
    }
    final rows = <Map<String, dynamic>>[];
    final ids = <String>{};
    for (final r in body['locations'] as List) {
      if (r is! Map<String, dynamic> || r['id'] is! String) throw unreadable;
      final id = r['id'] as String;
      if (id.isEmpty || id.trim() != id || !ids.add(id)) throw unreadable;
      rows.add(r);
    }
    return rows;
  }
}

/// A refusal replaces the previous station list. Throwing it like a network
/// failure would let Riverpod restore hidden stations on the next offline retry.
typedef StationRead = ({List<StationDetails>? stations, Object? refusal});

final stationsProvider = FutureProvider.autoDispose
    .family<StationRead, StationsKey>((ref, key) async {
      final reader = StationReader(ref.watch(apiClientProvider));
      try {
        return (stations: await reader.read(key), refusal: null);
      } on ApiException catch (e) {
        if (e is SessionUnconfirmedException ||
            !const {401, 403, 404, 410}.contains(e.statusCode)) {
          rethrow;
        }
        return (stations: null, refusal: e);
      } on FormatException catch (e) {
        // Includes a response for a different workplace.
        return (stations: null, refusal: e);
      }
    });

String stationErrorText(Object e) {
  if (e is FormatException) {
    return 'The server sent station details this app cannot read.';
  }
  if (e is! ApiException) {
    return 'Not reachable. Check your connection and try again.';
  }
  final code = e.statusCode;
  if (code == 401 && e is! SessionUnconfirmedException) {
    return 'Sign in again to see these station details.';
  }
  if (code == 403) {
    return 'Your role cannot open these station details. Ask your manager.';
  }
  if (code == 404 || code == 410) {
    return 'Azaman could not find this workplace’s stations.';
  }
  if (code >= 500) return 'The server had a problem. Try again in a moment.';
  final said = e.message.trim();
  return said.isEmpty ? 'The station details did not load.' : said;
}
