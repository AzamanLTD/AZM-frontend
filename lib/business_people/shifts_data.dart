// lib/business_people/shifts_data.dart
// =============================================================================
// WHO WORKS WHEN, for the person who plans it.
//
//   GET    /business-os/shifts?startDate=&endDate=   the week
//   POST   /business-os/shifts/rotation              one shift, or many at once
//   PATCH  /business-os/shifts/:id                   other times, somebody else
//   DELETE /business-os/shifts/:id                   taken off
//   POST   /business-os/shifts/:id/no-show           they did not come
//   POST   /business-os/shifts/:id/clock-out         they forgot to end it
//   GET    /business-os/shifts/swaps?status=PENDING  who asks to change
//   POST   /business-os/shifts/swaps/:id/approve | reject
//
// The server refuses a shift over another one or on a day off, and tells the
// people themselves. A shift counts on the day it starts, by this phone.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';

DateTime dayOf(DateTime at) => DateTime(at.year, at.month, at.day);
DateTime dayAfter(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);
DateTime mondayOf(DateTime at) => dayAfter(dayOf(at), 1 - at.weekday);
String dayOnly(DateTime day) => DateFormat('yyyy-MM-dd').format(day);
String clockWords(DateTime at) => DateFormat('HH:mm').format(at);

/// "08:00 to 16:00", and whether it ends the next morning.
String timeWords(DateTime start, DateTime end) => [
  '${clockWords(start)} to ${clockWords(end)}',
  if (dayOf(end) != dayOf(start)) 'next day',
].join(', ');

Json _user(Object? person) => readMap(readMap(person)['user']);
String _nameOf(Object? person) =>
    readText(_user(person)['displayName']) ??
    readText(_user(person)['username']) ??
    'Somebody';

@immutable
class Shift {
  const Shift({
    required this.id,
    required this.personId,
    required this.name,
    required this.start,
    required this.end,
    required this.status,
    this.picture,
    this.branchId,
    this.label,
    this.breakMinutes = 0,
    this.open = false,
    this.cameAt,
    this.leftAt,
  });

  final String id;
  final String personId;
  final String name;
  final String? picture;
  final DateTime start;
  final DateTime end;

  /// SCHEDULED, CLOCKED_IN, LATE, CLOCKED_OUT or NO_SHOW.
  final String status;
  final String? branchId;
  final String? label;
  final int breakMinutes;

  /// Planned for somebody who left: nobody is coming.
  final bool open;
  final DateTime? cameAt;
  final DateTime? leftAt;

  bool get planned => status == 'SCHEDULED';
  bool get running => status == 'CLOCKED_IN' || status == 'LATE';
  DateTime get day => dayOf(start);

  /// Null while there is nothing to add to the times.
  String? words(DateTime now) => switch (status) {
    _ when open => 'Nobody has it',
    'CLOCKED_IN' || 'LATE' when now.isAfter(end) => 'Not ended yet',
    'CLOCKED_IN' => 'At work',
    'LATE' => 'At work, came late',
    'CLOCKED_OUT' => 'Done',
    'NO_SHOW' => 'Did not come',
    _ when now.isAfter(end) => 'Never started',
    _ when now.isAfter(start) => 'Not here yet',
    _ => null,
  };

  static Shift? read(Json j) {
    final start = readTime(j['startTime']), end = readTime(j['endTime']);
    final id = readText(j['id']);
    if (id == null || start == null || end == null) return null;
    return Shift(
      id: id,
      personId: readText(j['employeeId']) ?? '',
      name: _nameOf(j['employee']),
      picture: readText(_user(j['employee'])['profilePictureUrl']),
      start: start,
      end: end,
      status: readText(j['status']) ?? 'SCHEDULED',
      branchId: readText(j['locationId']),
      label: readText(j['shiftLabel']),
      breakMinutes: readInt(j['breakMinutes']) ?? 0,
      open: j['isOpen'] == true,
      cameAt: readTime(j['clockInTime']),
      leftAt: readTime(j['clockOutTime']),
    );
  }
}

/// Somebody asks a colleague to work for them, and the colleague agreed.
@immutable
class ShiftSwap {
  const ShiftSwap({
    required this.id,
    required this.from,
    required this.to,
    required this.shift,
    this.back,
    this.picture,
    this.reason,
  });

  final String id;
  final String from;
  final String to;
  final (DateTime, DateTime) shift;

  /// What the colleague gives in return, if anything.
  final (DateTime, DateTime)? back;
  final String? picture;
  final String? reason;

  static (DateTime, DateTime)? _times(Object? v) {
    final start = readTime(readMap(v)['startTime']);
    final end = readTime(readMap(v)['endTime']);
    return start == null || end == null ? null : (start, end);
  }

  /// Null while nobody has agreed to take it: there is nothing to decide.
  static ShiftSwap? read(Json j) {
    final shift = _times(j['requestingShift']);
    final id = readText(j['id']);
    if (id == null || shift == null || j['claimingEmployee'] is! Map) {
      return null;
    }
    return ShiftSwap(
      id: id,
      from: _nameOf(j['requestingEmployee']),
      to: _nameOf(j['claimingEmployee']),
      shift: shift,
      back: _times(j['claimingShift']),
      picture: readText(_user(j['requestingEmployee'])['profilePictureUrl']),
      reason: readText(j['reason']),
    );
  }
}

/// A shift to be.
@immutable
class NewShift {
  const NewShift({
    required this.personId,
    required this.name,
    required this.start,
    required this.end,
    this.branchId,
    this.label,
    this.breakMinutes = 30,
  });

  /// The same one, [days] later on the clock.
  factory NewShift.again(Shift s, {required int days}) {
    DateTime later(DateTime t) =>
        DateTime(t.year, t.month, t.day + days, t.hour, t.minute);
    return NewShift(
      personId: s.personId,
      name: s.name,
      start: later(s.start),
      end: later(s.end),
      branchId: s.branchId,
      label: s.label,
      breakMinutes: s.breakMinutes,
    );
  }

  final String personId;
  final String name;
  final DateTime start;
  final DateTime end;
  final String? branchId;
  final String? label;
  final int breakMinutes;

  Json toJson() => {
    'employeeId': personId,
    'date': start.toUtc().toIso8601String(),
    'startTime': start.toUtc().toIso8601String(),
    'endTime': end.toUtc().toIso8601String(),
    'breakMinutes': breakMinutes,
    'locationId': ?branchId,
    'label': ?label,
  };
}

/// One that could not be planned, and why.
typedef NotPlanned = ({NewShift shift, String why});
typedef PlannedShifts = ({int made, List<NotPlanned> not});

class ShiftsApi extends BusinessApi {
  ShiftsApi(super.client, super.businessId);

  static const _shifts = '/business-os/shifts';

  static List<Json> _rows(Json body, String key) => switch (body[key]) {
    final List<dynamic> rows => readList(rows, (j) => j),
    _ => throw const FormatException('The shifts could not be read.'),
  };

  Future<List<Shift>> week(DateTime monday) async {
    // A day either side: the server counts days by its own clock.
    final body = await read(
      '$_shifts?startDate=${dayOnly(dayAfter(monday, -1))}'
      '&endDate=${dayOnly(dayAfter(monday, 8))}',
    );
    final next = dayAfter(monday, 7);
    return [
      for (final row in _rows(body, 'shifts'))
        if (Shift.read(row) case final s?)
          if (!s.start.isBefore(monday) && s.start.isBefore(next)) s,
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  Future<List<ShiftSwap>> swaps() async => [
    for (final row in _rows(
      await read('$_shifts/swaps?status=PENDING'),
      'swaps',
    ))
      ?ShiftSwap.read(row),
  ];

  static String _why(Json skipped) => switch (skipped['code']) {
    'ON_LEAVE' => 'has the day off',
    'SHIFT_OVERLAP' => 'has another shift then',
    'PERSON_NOT_ACTIVE' || 'PERSON_NOT_FOUND' => 'does not work here now',
    'BRANCH_NOT_FOUND' => 'that branch is closed',
    _ => readText(skipped['message']) ?? 'could not be planned',
  };

  Future<PlannedShifts> plan(List<NewShift> shifts) async {
    final body = await post('$_shifts/rotation', {
      'rotationPattern': [for (final s in shifts) s.toJson()],
      'skipRefused': true,
    });
    return (
      made: _rows(body, 'shifts').length,
      not: [
        for (final row in readList(body['skipped'], (j) => j))
          if (readInt(row['index']) case final i? when i < shifts.length)
            (shift: shifts[i], why: _why(row)),
      ],
    );
  }

  Future<void> move(Shift s, DateTime start, DateTime end) =>
      patch('$_shifts/${inPath(s.id)}', {
        'startTime': start.toUtc().toIso8601String(),
        'endTime': end.toUtc().toIso8601String(),
      });

  Future<void> give(Shift s, String personId) =>
      patch('$_shifts/${inPath(s.id)}', {'employeeId': personId});

  Future<void> takeOff(Shift s) => remove('$_shifts/${inPath(s.id)}');

  Future<void> didNotCome(Shift s) => post('$_shifts/${inPath(s.id)}/no-show');

  Future<void> endedAt(Shift s, DateTime at) => post(
    '$_shifts/${inPath(s.id)}/clock-out',
    {'at': at.toUtc().toIso8601String(), 'reason': 'Forgot to end the shift'},
  );

  Future<void> answer(ShiftSwap swap, {required bool yes}) =>
      post('$_shifts/swaps/${inPath(swap.id)}/${yes ? 'approve' : 'reject'}');
}

final shiftsApiProvider = Provider.autoDispose.family<ShiftsApi, String>(
  (ref, businessId) => ShiftsApi(ref.watch(apiClientProvider), businessId),
);

final shiftWeekProvider = FutureProvider.autoDispose
    .family<List<Shift>, (String, DateTime)>(
      (ref, of) => ref.watch(shiftsApiProvider(of.$1)).week(of.$2),
    );

final swapsWaitingProvider = FutureProvider.autoDispose
    .family<List<ShiftSwap>, String>(
      (ref, id) => ref.watch(shiftsApiProvider(id)).swaps(),
    );
