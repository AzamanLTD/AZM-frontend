// lib/models/stay_when.dart
// =============================================================================
// WHEN A STAY IS, said the same way everywhere: "12 Jan to 14 Jan · 2 nights"
// for nights, "12 Jan, 09:00 to 17:00" for a room by the day (never nights),
// "12 Jan at 14:00" for a booking that is not a room.
//
// Days are the hotel's calendar days and times are Ghana's, which is UTC, so a
// phone in another country never moves a stay to another date.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'package:azaman/utils/az_money.dart';

final _day = DateFormat('d MMM');
final _sent = DateFormat('yyyy-MM-dd');

String? _text(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

/// A calendar day without a time, from a date or a moment.
DateTime? stayDay(Object? v) {
  final t = v is DateTime ? v : DateTime.tryParse(_text(v) ?? '');
  if (t == null) return null;
  final u = t.isUtc ? t : (_text(v)?.contains('T') ?? false ? t.toUtc() : t);
  return DateTime(u.year, u.month, u.day);
}

String nightsText(int nights) => nights == 1 ? '1 night' : '$nights nights';

/// From when until when a hotel lets rooms for the day: "09:00" to "17:00".
typedef DayHours = ({String from, String until});

/// The hours in the server's `dayStay`, or null: that hotel sells no days.
DayHours? readDayHours(Object? v) {
  if (v is! Map) return null;
  final from = _text(v['from']);
  final until = _text(v['until']);
  return from == null || until == null ? null : (from: from, until: until);
}

@immutable
class StayWhen {
  const StayWhen.nights(this.first, DateTime this.last)
    : from = null,
      until = null,
      isRoom = true;

  const StayWhen.day(this.first, {required this.from, required this.until})
    : last = null,
      isRoom = true;

  const StayWhen.moment(this.first, this.from)
    : last = null,
      until = null,
      isRoom = false;

  /// The day it begins.
  final DateTime first;

  /// The day a night guest leaves; null for a day stay.
  final DateTime? last;
  final String? from;
  final String? until;
  final bool isRoom;

  bool get forDay => isRoom && last == null;

  int? get nights => last == null
      ? null
      : DateTime.utc(
          last!.year,
          last!.month,
          last!.day,
        ).difference(DateTime.utc(first.year, first.month, first.day)).inDays;

  /// How long: "2 nights" or "For the day".
  String get length => forDay ? 'For the day' : nightsText(nights ?? 0);

  String get words {
    if (!isRoom) {
      return from == null
          ? _day.format(first)
          : '${_day.format(first)} at $from';
    }
    if (forDay) {
      return from == null || until == null
          ? '${_day.format(first)}, for the day'
          : '${_day.format(first)}, $from to $until';
    }
    return '${_day.format(first)} to ${_day.format(last!)} · '
        '${nightsText(nights!)}';
  }

  /// As a list or a calendar asks for it.
  String get firstSent => _sent.format(first);
  String? get lastSent => last == null ? null : _sent.format(last!);

  static String? _time(Object? v) {
    final t = DateTime.tryParse(_text(v) ?? '')?.toUtc();
    return t == null ? null : DateFormat('HH:mm').format(t);
  }

  /// A stay as the server sends it: `kind` DAY or NIGHT with `from` and
  /// `until`, and the dates. [room] false when it is no hotel's.
  static StayWhen? read(Map json, {bool room = true}) {
    final first = stayDay(json['checkIn'] ?? json['startDatetime']);
    if (first == null) return null;
    if (!room) return StayWhen.moment(first, _time(json['startDatetime']));
    if (_text(json['kind'])?.toUpperCase() == 'DAY') {
      return StayWhen.day(
        first,
        from: _text(json['from']) ?? _time(json['startDatetime']),
        until: _text(json['until']) ?? _time(json['endDatetime']),
      );
    }
    final last = stayDay(json['checkOut'] ?? json['endDatetime']);
    return last == null || !last.isAfter(first)
        ? null
        : StayWhen.nights(first, last);
  }

  @override
  bool operator ==(Object other) =>
      other is StayWhen &&
      other.first == first &&
      other.last == last &&
      other.from == from &&
      other.until == until &&
      other.isRoom == isRoom;

  @override
  int get hashCode => Object.hash(first, last, from, until, isRoom);
}

/// Other dates the business offered, waiting for the guest's yes or no.
@immutable
class OtherDates {
  const OtherDates({
    required this.when,
    this.price,
    this.message,
    this.answerBy,
  });

  final StayWhen when;

  /// Cedis for those dates; null when the server gave none.
  final String? price;
  final String? message;
  final DateTime? answerBy;

  String? get priceWords => AzMoney.ghsExact(price);

  /// A row without its own kind keeps the kind of the booking, [room].
  static OtherDates? read(Object? json, {bool room = true}) {
    if (json is! Map) return null;
    final when = StayWhen.read(json, room: room);
    return when == null
        ? null
        : OtherDates(
            when: when,
            price: _text(json['priceGhs']),
            message: _text(json['message']),
            answerBy: DateTime.tryParse(_text(json['answerBy']) ?? ''),
          );
  }
}

/// Until when somebody must answer: "Answer within 12 minutes", "Answer by
/// 14:30 today". Null when nothing says so.
String? answerWords(DateTime? by, {DateTime? now}) {
  if (by == null) return null;
  final at = by.toUtc();
  final here = (now ?? DateTime.now()).toUtc();
  final left = at.difference(here).inMinutes;
  if (left < 1) return 'The time to answer is over';
  if (left < 60) {
    return 'Answer within ${left == 1 ? '1 minute' : '$left minutes'}';
  }
  final time = DateFormat('HH:mm').format(at);
  final today =
      at.year == here.year && at.day == here.day && at.month == here.month;
  return today
      ? 'Answer by $time today'
      : 'Answer by $time, ${_day.format(at)}';
}
