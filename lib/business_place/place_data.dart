// lib/business_place/place_data.dart
// =============================================================================
// THE PLACE ITSELF: what a business is called, where it is, when it is open,
// its tables and its papers.
//
//   GET    /business/me                                    its own facts
//   PATCH  /business/profile                               one of them changed
//   PATCH  /business-os/pause                              closed for now, or back
//   GET    /business/locations                             the branches
//   POST   /business/locations                             a new one
//   PATCH  /business/locations/:id                         one thing about it
//   POST   /business-os/locations/:id/hours-exceptions     a special day
//   DELETE /business-os/locations/:id/hours-exceptions/:id
//   POST   /business/locations/:id/tables                  a table
//   DELETE /business/tables/:id
//   GET    /business-os/restaurant/tables/:id/qr           its code
//   POST   /business-os/restaurant/tables/:id/qr/rotate    a new code
//   GET    /business/kyb/status                            the papers
//   POST   /business/kyb/submit                            one paper
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';

const weekDays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const weekDayNames = {
  'mon': 'Monday',
  'tue': 'Tuesday',
  'wed': 'Wednesday',
  'thu': 'Thursday',
  'fri': 'Friday',
  'sat': 'Saturday',
  'sun': 'Sunday',
};

const closedDay = 'closed';
const wholeDay = '00:00-24:00';

/// "08:00 to 22:00", "All day", "Closed", or "Not said".
String hoursWords(String? hours) {
  if (hours == null) return 'Not said';
  if (hours == closedDay) return 'Closed';
  if (hours == wholeDay) return 'All day';
  final (from, until) = splitHours(hours);
  return from == null || until == null ? 'Not said' : '$from to $until';
}

(String?, String?) splitHours(String? hours) {
  final parts = hours?.split('-') ?? const [];
  return parts.length == 2
      ? (parts.first.trim(), parts.last.trim())
      : (null, null);
}

/// "6 March 2027".
String dayWords(DateTime d) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// "2027-03-06", as the server keeps a day.
String dayWire(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

@immutable
class SpecialDay {
  const SpecialDay({
    required this.id,
    required this.day,
    required this.hours,
    this.note,
  });

  final String id;
  final DateTime day;

  /// "closed" or "09:00-13:00".
  final String hours;
  final String? note;

  static SpecialDay? read(Json j) {
    final day = DateTime.tryParse(readText(j['date']) ?? '');
    final id = readText(j['id']);
    if (day == null || id == null) return null;
    return SpecialDay(
      id: id,
      day: day,
      hours: j['isClosed'] == true
          ? closedDay
          : '${readText(j['openTime']) ?? ''}-${readText(j['closeTime']) ?? ''}',
      note: readText(j['note']),
    );
  }
}

typedef TableOf = ({String id, String name});

@immutable
class Branch {
  const Branch({
    required this.id,
    required this.name,
    this.address,
    this.phone,
    this.latitude,
    this.longitude,
    this.week = const {},
    this.main = false,
    this.running = true,
    this.open,
    this.special = const [],
    this.tables = const [],
  });

  final String id;
  final String name;
  final String? address;
  final String? phone;
  final double? latitude;
  final double? longitude;

  /// By day: "08:00-22:00" or "closed". A day not said is left out.
  final Map<String, String> week;
  final bool main;

  /// False once the branch was closed for good.
  final bool running;

  /// Whether it is open now, by the server's clock. Null when it cannot say.
  final bool? open;
  final List<SpecialDay> special;
  final List<TableOf> tables;

  bool get onMap => latitude != null && longitude != null;

  String? hoursOn(DateTime day) {
    for (final s in special) {
      if (dayWire(s.day) == dayWire(day)) return s.hours;
    }
    return week[weekDays[day.weekday - 1]];
  }

  factory Branch.fromJson(Json j) {
    final week = readMap(j['operatingHours']);
    return Branch(
      id: readText(j['id']) ?? '',
      name: readText(j['label']) ?? '—',
      address: readText(j['address']),
      phone: readText(j['phoneNumber']),
      latitude: double.tryParse(readText(j['latitude']) ?? ''),
      longitude: double.tryParse(readText(j['longitude']) ?? ''),
      week: {for (final d in weekDays) d: ?readText(week[d])},
      main: j['isPrimary'] == true,
      running: j['isActive'] != false,
      open: switch (j['openState']) {
        'open' => true,
        'closed' => false,
        _ => null,
      },
      special: [
        for (final s in readList(j['specialDays'], SpecialDay.read)) ?s,
      ],
      tables: readList(
        j['tables'],
        (t) => (id: readText(t['id']) ?? '', name: readText(t['label']) ?? '—'),
      ),
    );
  }
}

/// How far Azaman's look at the papers has come.
enum Checked { notSent, looking, refused, done }

@immutable
class Place {
  const Place({
    required this.id,
    required this.name,
    required this.kind,
    required this.isOwner,
    required this.rights,
    this.about,
    this.phone,
    this.email,
    this.logo,
    this.cover,
    this.paused = false,
    this.checked = Checked.notSent,
    this.tableCodes = false,
    this.tableBookings = false,
  });

  final String id;
  final String name;
  final String kind;
  final bool isOwner;
  final Set<String> rights;
  final String? about;
  final String? phone;
  final String? email;
  final String? logo;
  final String? cover;

  /// Closed for now by the business itself.
  final bool paused;
  final Checked checked;

  /// Whether guests may open a bill from the code on their table.
  final bool tableCodes;

  /// Whether guests may ask for a table ahead of time.
  final bool tableBookings;

  bool can(String right) =>
      isOwner || rights.contains('*') || rights.contains(right);

  bool get mayChange => can('settings.manage');
  bool get mayBranches => can('locations.manage');
  bool get mayTables => can('restaurant.tables.manage') || mayBranches;
  bool get serves => kind == 'FOOD_BEVERAGE' || kind == 'RESTAURANT';

  /// What such a business calls one of its places.
  String get branchWord => switch (kind) {
    'FUEL' || 'LOGISTICS' || 'TRANSIT' => 'station',
    _ => 'branch',
  };

  static Checked checkedOf(Object? wire) => switch (wire) {
    'VERIFIED' => Checked.done,
    'PENDING' => Checked.looking,
    'REJECTED' => Checked.refused,
    _ => Checked.notSent,
  };

  factory Place.fromJson(Json body) {
    final b = readMap(body['business']);
    final access = readMap(body['access']);
    if (b.isEmpty) throw const FormatException('The business did not come.');
    return Place(
      id: readText(b['id']) ?? '',
      name: readText(b['businessName']) ?? '—',
      kind: readText(b['category']) ?? '',
      isOwner: access['isOwner'] == true,
      rights: readTexts(access['permissions']).toSet(),
      about: readText(b['description']),
      phone: readText(b['phoneNumber']),
      email: readText(b['contactEmail']),
      logo: readText(b['logoUrl']),
      cover: readText(b['coverPhotoUrl']),
      paused: b['isPausedByOwner'] == true,
      checked: checkedOf(b['kybStatus']),
      tableCodes: b['selfServiceDineIn'] == true,
      tableBookings: b['acceptsReservations'] == true,
    );
  }
}

/// One of the papers Azaman asks a business for.
@immutable
class Paper {
  const Paper(this.type, this.name, {this.state = Checked.notSent, this.why});

  final String type;
  final String name;
  final Checked state;

  /// What was wrong with it, when it was refused.
  final String? why;

  static const _names = {
    'BUSINESS_REGISTRATION_CERT': 'Business registration certificate',
    'DIRECTOR_ID_FRONT': "Owner's ID card, front",
    'DIRECTOR_ID_BACK': "Owner's ID card, back",
    'SELFIE_WITH_ID': 'You, holding the ID card',
    'TAX_IDENTIFICATION': 'Tax number (TIN)',
    'PROOF_OF_ADDRESS': 'Proof of address',
    'OTHER': 'Something else',
  };

  static List<Paper> all(Object? sent) {
    final by = {
      for (final d in readList(sent, (d) => d)) readText(d['documentType']): d,
    };
    return [
      for (final e in _names.entries)
        Paper(
          e.key,
          e.value,
          state: switch (by[e.key]?['status']) {
            'APPROVED' => Checked.done,
            'REJECTED' => Checked.refused,
            null => Checked.notSent,
            _ => Checked.looking,
          },
          why: readText(by[e.key]?['reviewNotes']),
        ),
    ];
  }
}

typedef Papers = ({Checked state, List<Paper> all});

class PlaceApi extends BusinessApi {
  PlaceApi(super.client, super.businessId, {super.upload});

  Future<Place> place() async => Place.fromJson(await read('/business/me'));

  Future<void> change(Json fields) => patch('/business/profile', fields);

  Future<void> close(bool forNow) =>
      patch('/business-os/pause', {'paused': forNow});

  Future<List<Branch>> branches() async {
    final body = await read('/business/locations');
    if (body['locations'] is! List) {
      throw const FormatException('The branches did not come.');
    }
    return readList(body['locations'], Branch.fromJson);
  }

  Future<void> addBranch(Json fields) => post('/business/locations', fields);

  Future<void> changeBranch(String id, Json fields) =>
      patch('/business/locations/${inPath(id)}', fields);

  /// [hours] is "closed" or "09:00-13:00".
  Future<void> addSpecialDay(String branch, DateTime day, String hours) {
    final (from, until) = splitHours(hours);
    return post('/business-os/locations/${inPath(branch)}/hours-exceptions', {
      'date': dayWire(day),
      'isClosed': hours == closedDay,
      'openTime': ?from,
      'closeTime': ?until,
    });
  }

  Future<void> removeSpecialDay(String branch, String id) => remove(
    '/business-os/locations/${inPath(branch)}/hours-exceptions/${inPath(id)}',
  );

  Future<void> addTable(String branch, String name) =>
      post('/business/locations/${inPath(branch)}/tables', {'label': name});

  Future<void> removeTable(String id) =>
      remove('/business/tables/${inPath(id)}');

  Future<String> tableCode(String id) async =>
      _code(await read('/business-os/restaurant/tables/${inPath(id)}/qr'));

  /// The code printed before stops working at once.
  Future<String> newTableCode(String id) async => _code(
    await post('/business-os/restaurant/tables/${inPath(id)}/qr/rotate'),
  );

  static String _code(Json body) =>
      readText(readMap(body['qr'])['url']) ??
      (throw const FormatException('The code did not come.'));

  Future<Papers> papers() async {
    final body = await read('/business/kyb/status');
    return (
      state: Place.checkedOf(body['kybStatus']),
      all: Paper.all(body['documents']),
    );
  }

  Future<void> sendPaper(String type, String address) =>
      post('/business/kyb/submit', {
        'documents': [
          {'documentType': type, 'documentUrl': address},
        ],
      });
}

final placeApiProvider = Provider.autoDispose.family<PlaceApi, String>(
  (ref, businessId) => PlaceApi(
    ref.watch(apiClientProvider),
    businessId,
    upload: ref.watch(businessServiceProvider),
  ),
);

final placeProvider = FutureProvider.autoDispose.family<Place, String>(
  (ref, id) => ref.watch(placeApiProvider(id)).place(),
);

/// Asked only for somebody who may see them.
final branchesProvider = FutureProvider.autoDispose
    .family<List<Branch>, String>(
      (ref, id) => ref.watch(placeApiProvider(id)).branches(),
    );

final papersProvider = FutureProvider.autoDispose.family<Papers, String>(
  (ref, id) => ref.watch(placeApiProvider(id)).papers(),
);

void readPlaceAgain(WidgetRef ref, String businessId) {
  ref.invalidate(placeProvider(businessId));
  ref.invalidate(branchesProvider(businessId));
}
