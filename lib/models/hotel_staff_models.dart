// =============================================================================
// A hotel's staff on their phones: the housekeeper's rooms and the front
// desk's day. Shapes from routes/businessOSHotelStaffRoutes.js (my rooms) and
// GET /api/business-os/hotel/front-desk (hotelOpsService.getFrontDeskOverview).
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/models/stay_when.dart';

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

int _int(Object? v, int fallback) =>
    v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;

/// "450" and "450.5" as "450.00" and "450.50", digit for digit.
String? twoDecimals(Object? v) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(_str(v) ?? '');
  return m == null ? null : '${m[1]}.${(m[2] ?? '').padRight(2, '0')}';
}

DateTime? _time(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// A room as a staff screen needs it.
class StaffRoom {
  const StaffRoom({
    required this.id,
    required this.number,
    this.floor,
    this.status,
    this.roomType,
  });

  final String id;
  final String number;
  final int? floor;
  final String? status;
  final String? roomType;

  static StaffRoom? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _str(json['id']);
    final number = _str(json['roomNumber']);
    if (id == null || number == null) return null;
    return StaffRoom(
      id: id,
      number: number,
      floor: json['floor'] is num ? (json['floor'] as num).toInt() : null,
      status: _str(json['status']),
      roomType: _str(json['roomType']),
    );
  }
}

/// What a housekeeping task is, in words a housekeeper uses.
String housekeepingTaskLabel(String type) => switch (type) {
  'CHECKOUT_CLEAN' => 'Checkout clean',
  'DAILY_REFRESH' => 'Daily refresh',
  'DEEP_CLEAN' => 'Deep clean',
  'INSPECTION' => 'Inspection',
  'GUEST_TOWELS' => 'Fresh towels',
  'GUEST_HOUSEKEEPING' => 'Clean the room',
  'GUEST_AMENITY' => 'Something for the room',
  'MAINTENANCE' => 'Repair',
  _ => 'Task',
};

class HousekeepingTask {
  const HousekeepingTask({
    required this.id,
    required this.taskType,
    required this.status,
    required this.priority,
    required this.mine,
    required this.forGuest,
    this.description,
    this.beforePhotoUrl,
    this.afterPhotoUrl,
    this.room,
    this.completedAt,
    this.needsRework = false,
    this.inspectionReason,
    this.checklistVersion,
    this.checklist = const [],
  });

  final String id;
  final String taskType;
  final String status;

  /// 1 is urgent, 5 is normal.
  final int priority;
  final bool mine;

  /// Tied to a guest's stay: a guest asked, or a guest is in the room.
  final bool forGuest;
  final String? description;
  final String? beforePhotoUrl;
  final String? afterPhotoUrl;
  final StaffRoom? room;
  final DateTime? completedAt;

  /// Mine, and open again because it failed its inspection.
  final bool needsRework;

  /// What the inspector wrote; null when nothing was written. The server only
  /// sends it to the person whose task it is.
  final String? inspectionReason;
  final String? checklistVersion;
  final List<({String task, bool? done})> checklist;

  bool confirmsReview(HousekeepingTask original) {
    if (original.checklistVersion == null) return true;
    return room?.id == original.room?.id &&
        checklist.length == original.checklist.length &&
        checklist.indexed.every(
          (entry) =>
              entry.$2.done == true &&
              entry.$2.task == original.checklist[entry.$1].task,
        );
  }

  String get label => housekeepingTaskLabel(taskType);
  bool get urgent => priority <= 2;
  bool get underWay => status == 'IN_PROGRESS';

  factory HousekeepingTask.fromJson(Map json) => HousekeepingTask(
    id: _str(json['id']) ?? '',
    taskType: _str(json['taskType']) ?? '',
    status: _str(json['status']) ?? 'PENDING',
    priority: _int(json['priority'], 5),
    mine: json['mine'] == true,
    forGuest: json['forGuest'] == true,
    description: _str(json['description']),
    beforePhotoUrl: _str(json['beforePhotoUrl']),
    afterPhotoUrl: _str(json['afterPhotoUrl']),
    room: StaffRoom.fromJson(json['room']),
    completedAt: _time(json['completedAt']),
    needsRework: json['needsRework'] == true,
    inspectionReason: _str(json['inspectionReason']),
    checklistVersion: _str(json['checklistVersion']),
    checklist: [
      if (json['checklistItems'] case final List items)
        for (final item in items.whereType<Map>())
          if (item['task'] case final String task when task.trim().isNotEmpty)
            (
              task: task.trim(),
              done: item['done'] is bool ? item['done'] as bool : null,
            ),
    ],
  );
}

List<HousekeepingTask> _tasks(Object? v) => v is List
    ? v
          .whereType<Map>()
          .map(HousekeepingTask.fromJson)
          .where((t) => t.id.isNotEmpty)
          .toList()
    : const [];

/// GET /api/business-os/hotel/housekeeping/mine.
class MyRooms {
  const MyRooms({
    required this.mine,
    required this.open,
    required this.doneToday,
  });

  final List<HousekeepingTask> mine;
  final List<HousekeepingTask> open;
  final List<HousekeepingTask> doneToday;

  /// Mine that an inspector sent back, and the rest of mine.
  List<HousekeepingTask> get sentBack =>
      mine.where((t) => t.needsRework).toList();
  List<HousekeepingTask> get assigned =>
      mine.where((t) => !t.needsRework).toList();

  factory MyRooms.fromJson(Map json) => MyRooms(
    mine: _tasks(json['mine']),
    open: _tasks(json['open']),
    doneToday: _tasks(json['doneToday']),
  );
}

/// One stay on the front desk's day.
class FrontDeskStay {
  const FrontDeskStay({
    required this.id,
    required this.status,
    this.reference,
    this.guestName,
    this.start,
    this.end,
    this.partySize,
    this.room,
    this.when,
    this.late = false,
    this.amountGhs,
    this.hasAzaman = true,
  });

  final String id;
  final String status;
  final String? reference;
  final String? guestName;

  /// The dates in words: nights, or a day with its hours.
  final StayWhen? when;

  /// Still in the hotel after the time they had to leave.
  final bool late;

  /// What the guest agreed to pay, in cedis; null when it is not known.
  final String? amountGhs;

  /// False for a guest the desk wrote down by name.
  final bool hasAzaman;
  final DateTime? start;
  final DateTime? end;
  final int? partySize;
  final StaffRoom? room;

  String get guest => guestName ?? 'Guest';
  String get roomLabel => room == null ? 'No room yet' : 'Room ${room!.number}';

  factory FrontDeskStay.fromJson(Map json) {
    final customer = json['customer'];
    final guest = json['guest'];
    return FrontDeskStay(
      id: _str(json['id']) ?? '',
      status: (_str(json['status']) ?? '').toUpperCase(),
      reference: _str(json['reservationRef']),
      guestName: customer is Map ? _str(PersonName.of(customer)) : null,
      start: _time(json['startDatetime']),
      end: _time(json['endDatetime']),
      partySize: json['partySize'] is num
          ? (json['partySize'] as num).toInt()
          : null,
      room: StaffRoom.fromJson(json['room']),
      when: StayWhen.read(json),
      late: json['lateDeparture'] == true,
      amountGhs: twoDecimals(json['amountGhs']),
      hasAzaman: guest is! Map || guest['hasAzaman'] != false,
    );
  }
}

List<FrontDeskStay> _stays(Object? v) => v is List
    ? v
          .whereType<Map>()
          .map(FrontDeskStay.fromJson)
          .where((s) => s.id.isNotEmpty)
          .toList()
    : const [];

/// GET /api/business-os/hotel/front-desk?date=YYYY-MM-DD.
class FrontDeskDay {
  const FrontDeskDay({
    required this.arrivals,
    required this.departures,
    required this.inHouse,
    this.freeRooms,
    this.expectedEarlier = const [],
  });

  /// Confirmed guests who were due on an earlier day and have not come yet.
  final List<FrontDeskStay> expectedEarlier;

  final List<FrontDeskStay> arrivals;
  final List<FrontDeskStay> departures;
  final List<FrontDeskStay> inHouse;

  /// Rooms ready for a guest; null when the server did not say.
  final int? freeRooms;

  factory FrontDeskDay.fromJson(Map json) => FrontDeskDay(
    arrivals: _stays(json['arrivalList']),
    departures: _stays(json['departureList']),
    inHouse: _stays(json['inHouseList']),
    expectedEarlier: _stays(json['expectedEarlierList']),
    freeRooms: json['availableRooms'] is num
        ? (json['availableRooms'] as num).toInt()
        : null,
  );
}
