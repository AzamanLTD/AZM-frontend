// lib/business_people/people_data.dart
// =============================================================================
// THE PEOPLE OF A BUSINESS, for its owner and for managers with the rights.
//
//   GET    /business/me                              who is asking, their rights
//   GET    /business-os/employees                    the team
//   GET    /business-os/permission-templates         jobs and rights, in words
//   GET    /business-os/employees/:id/effect?act=    what a pause or removal does
//   PATCH  /business-os/employees/:id/role           another job
//   POST   /business-os/employees/:id/permissions    single rights
//   PATCH  /business-os/employees/:id/status         pause, resume
//   DELETE /business-os/employees/:id                remove
//   POST   /business-os/employees/:id/return         bring back
//   POST   /business-os/employees                    add somebody
//   GET    /business-os/time-off?status=PENDING      requests that wait
//   POST   /business-os/time-off/:id/approve | reject
//
// The server decides every act. What is worked out here only keeps a button
// away from somebody it would refuse.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const {};

/// The name they chose, else their handle.
String? _nameOf(Map<String, dynamic> user) =>
    _text(user['displayName']) ?? _text(user['username']);

String? _text(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

Set<String> _keys(Object? v) =>
    v is List ? v.map((e) => e.toString()).toSet() : const {};

/// The person using the page, at this business.
@immutable
class Hands {
  const Hands({
    required this.businessName,
    required this.kind,
    required this.isOwner,
    required this.rights,
  });

  final String businessName;

  /// FOOD_BEVERAGE, RETAIL, HOSPITALITY, LOGISTICS or FUEL.
  final String kind;
  final bool isOwner;
  final Set<String> rights;

  bool can(String right) =>
      isOwner || rights.contains('*') || rights.contains(right);

  /// Whether every one of [asked] is theirs to give.
  bool holdsAll(Set<String> asked) => asked.every(can);

  /// Whether they stand above [p]: the owner always, a manager only over
  /// somebody who holds nothing more than they do and leads nobody.
  bool above(Person p) => isOwner || (!p.leadsPeople && holdsAll(p.rights));

  factory Hands.fromJson(Map<String, dynamic> body) {
    final access = _map(body['access']);
    final business = _map(body['business']);
    return Hands(
      businessName: _text(business['businessName']) ?? '',
      kind: _text(business['category']) ?? '',
      isOwner: access['isOwner'] == true,
      rights: _keys(access['permissions']),
    );
  }
}

enum PersonState { working, paused, left, waiting }

@immutable
class Person {
  const Person({
    required this.id,
    required this.userId,
    required this.name,
    required this.role,
    required this.state,
    required this.rights,
    this.picture,
    this.atWork,
    this.rightsVersion,
    this.monthlyGhs,
    this.hourlyGhs,
    this.hourly = false,
  });

  final String id;
  final int? userId;
  final String name;
  final String role;
  final PersonState state;
  final Set<String> rights;
  final String? picture;

  /// Null when the server does not say.
  final bool? atWork;

  /// The mark of the role and rights this page read. Sent back with a change,
  /// so a save over somebody else's newer one is refused.
  final String? rightsVersion;

  /// Pay as text, sent only to those who may see it.
  final String? monthlyGhs;
  final String? hourlyGhs;

  /// Paid by the hour, else by the month.
  final bool hourly;

  /// Holds a right that only the owner may take from somebody.
  bool get leadsPeople =>
      rights.contains('employees.permissions') ||
      rights.contains('employees.terminate');

  factory Person.fromJson(Map<String, dynamic> j) {
    final user = _map(j['user']);
    return Person(
      id: _text(j['id']) ?? '',
      userId: (user['id'] as num?)?.toInt(),
      name: _nameOf(user) ?? 'No name yet',
      role: _text(j['role']) ?? '',
      state: switch (j['status']) {
        'SUSPENDED' => PersonState.paused,
        'TERMINATED' => PersonState.left,
        'ACTIVE' => PersonState.working,
        _ => PersonState.waiting,
      },
      rights: _keys(j['permissions']),
      picture: _text(user['profilePictureUrl']),
      atWork: j['atWork'] is bool ? j['atWork'] as bool : null,
      rightsVersion: _text(j['rightsVersion']),
      monthlyGhs: _text(j['salaryAmountGhs']),
      hourlyGhs: _text(j['hourlyRateGhs']),
      hourly: j['payrollType'] == 'HOURLY',
    );
  }
}

@immutable
class JobWords {
  const JobWords({
    required this.role,
    required this.label,
    required this.sentence,
    required this.rights,
    this.suits,
  });

  final String role;
  final String label;
  final String sentence;
  final Set<String> rights;

  /// The kinds of business it is for; null is all of them.
  final Set<String>? suits;
  bool fits(String kind) => suits == null || suits!.contains(kind);

  factory JobWords.fromJson(Map<String, dynamic> j) => JobWords(
    role: _text(j['role']) ?? '',
    label: _text(j['label']) ?? 'Staff',
    sentence: _text(j['sentence']) ?? '',
    rights: _keys(j['permissions']),
    suits: j['suits'] is List ? _keys(j['suits']) : null,
  );
}

@immutable
class RightWords {
  const RightWords({
    required this.key,
    required this.label,
    required this.group,
    required this.sentence,
  });

  final String key;
  final String label;
  final String group;
  final String sentence;

  factory RightWords.fromJson(Map<String, dynamic> j) => RightWords(
    key: _text(j['key']) ?? '',
    label: _text(j['label']) ?? '',
    group: _text(j['group']) ?? '',
    sentence: _text(j['sentence']) ?? '',
  );
}

@immutable
class RightGroup {
  const RightGroup({required this.id, required this.label, this.suits});

  final String id;
  final String label;
  final Set<String>? suits;
  bool fits(String kind) => suits == null || suits!.contains(kind);

  factory RightGroup.fromJson(Map<String, dynamic> j) => RightGroup(
    id: _text(j['id']) ?? '',
    label: _text(j['label']) ?? '',
    suits: j['suits'] is List ? _keys(j['suits']) : null,
  );
}

/// The server's words for jobs and rights, the same ones the web shows.
@immutable
class TeamWords {
  const TeamWords({
    required this.jobs,
    required this.rights,
    required this.groups,
  });

  final List<JobWords> jobs;
  final List<RightWords> rights;
  final List<RightGroup> groups;

  JobWords? job(String role) {
    for (final j in jobs) {
      if (j.role == role) return j;
    }
    return null;
  }

  String jobLabel(String role) => job(role)?.label ?? 'Staff';

  /// What [now] can do in words, against the usual of their job.
  String against(String role, Set<String> now) {
    final usual = job(role)?.rights;
    if (usual == null) return '';
    final changes = changesBetween(usual, now).count;
    return switch (changes) {
      0 => 'The usual',
      1 => '1 change',
      _ => '$changes changes',
    };
  }

  /// In the server's order, so a list reads the same every time. A right
  /// without words is counted and never shown as a code.
  RightChanges changesBetween(Set<String> before, Set<String> after) {
    final gained = <RightWords>[], lost = <RightWords>[];
    for (final r in rights) {
      final had = before.contains(r.key), has = after.contains(r.key);
      if (has && !had) gained.add(r);
      if (had && !has) lost.add(r);
    }
    return RightChanges(gained: gained, lost: lost);
  }

  factory TeamWords.fromJson(Map<String, dynamic> j) {
    List<T> read<T>(String key, T Function(Map<String, dynamic>) make) => [
      for (final row in j[key] as List? ?? const [])
        if (row is Map) make(row.cast<String, dynamic>()),
    ];
    return TeamWords(
      jobs: read('staffRoles', JobWords.fromJson),
      rights: read('rights', RightWords.fromJson),
      groups: read('groups', RightGroup.fromJson),
    );
  }
}

@immutable
class RightChanges {
  const RightChanges({required this.gained, required this.lost});

  final List<RightWords> gained;
  final List<RightWords> lost;
  int get count => gained.length + lost.length;
  bool get isEmpty => count == 0;
}

/// What a pause or a removal would do, counted by the server.
@immutable
class LeaveEffect {
  const LeaveEffect({
    required this.keepsShifts,
    required this.futureShifts,
    required this.atWork,
    required this.pairedPhones,
    required this.waitingRequests,
  });

  final bool keepsShifts;
  final int futureShifts;
  final bool atWork;
  final int pairedPhones;
  final int waitingRequests;

  factory LeaveEffect.fromJson(Map<String, dynamic> j) {
    int n(String key) => (j[key] as num?)?.toInt() ?? 0;
    return LeaveEffect(
      keepsShifts: j['keepsShifts'] == true,
      futureShifts: n('futureShifts'),
      atWork: j['openShift'] == true,
      pairedPhones: n('pairedPhones'),
      waitingRequests: n('waitingTimeOff') + n('waitingSwaps'),
    );
  }

  /// One sentence for each thing that really happens, and none for a zero.
  List<String> sentences({required bool pause}) {
    String many(int n, String one, String more) => n == 1 ? one : more;
    return [
      pause ? 'They cannot work here until you resume.' : 'Access ends now.',
      if (atWork) 'They are at work. Their shift is closed now.',
      if (pairedPhones > 0)
        many(
          pairedPhones,
          'Their phone is disconnected from the till.',
          'Their $pairedPhones phones are disconnected from the till.',
        ),
      if (futureShifts > 0)
        keepsShifts
            ? many(
                futureShifts,
                'Their planned shift stays.',
                'Their $futureShifts planned shifts stay.',
              )
            : many(
                futureShifts,
                '1 planned shift becomes open for others.',
                '$futureShifts planned shifts become open for others.',
              ),
      if (!pause && waitingRequests > 0)
        many(
          waitingRequests,
          'Their request that waits is closed.',
          'Their $waitingRequests requests that wait are closed.',
        ),
      if (!pause) 'Their hours and payslips are kept, and they can read them.',
    ];
  }
}

/// Days off somebody asks for.
@immutable
class DaysOff {
  const DaysOff({
    required this.id,
    required this.name,
    required this.first,
    required this.last,
    this.picture,
    this.reason,
  });

  final String id;
  final String name;
  final DateTime first;
  final DateTime last;
  final String? picture;
  final String? reason;

  static DaysOff? fromJson(Map<String, dynamic> j) {
    final first = DateTime.tryParse('${j['startDate']}');
    final last = DateTime.tryParse('${j['endDate']}');
    final user = _map(_map(j['employee'])['user']);
    if (first == null || last == null || _text(j['id']) == null) return null;
    return DaysOff(
      id: j['id'].toString(),
      name: _nameOf(user) ?? 'Somebody',
      first: first,
      last: last,
      picture: _text(user['profilePictureUrl']),
      reason: _text(j['reason']),
    );
  }
}

class PeopleApi {
  PeopleApi(this._client, this.businessId)
    : _headers = workplaceHeaders(businessId);

  final ApiClient _client;
  final String businessId;
  final Map<String, String>? _headers;

  static const _people = '/business-os/employees';
  String _one(String id, [String more = '']) =>
      '$_people/${Uri.encodeComponent(id)}$more';

  Map<String, dynamic> _body(dynamic res) => _map(jsonDecode(res.body));

  Future<Hands> hands() async => Hands.fromJson(
    _body(await _client.get('/business/me', headers: _headers)),
  );

  Future<List<Person>> people() async {
    final rows = _body(await _client.get(_people, headers: _headers));
    if (rows['employees'] is! List) {
      throw const FormatException('The list of people did not come.');
    }
    return [
      for (final row in rows['employees'] as List)
        if (row is Map) Person.fromJson(row.cast<String, dynamic>()),
    ];
  }

  Future<TeamWords> words() async => TeamWords.fromJson(
    _body(
      await _client.get('/business-os/permission-templates', headers: _headers),
    ),
  );

  Future<List<DaysOff>> waiting() async {
    final body = _body(
      await _client.get(
        '/business-os/time-off?status=PENDING',
        headers: _headers,
      ),
    );
    return [
      for (final row in body['requests'] as List? ?? const [])
        if (row is Map) ?DaysOff.fromJson(row.cast<String, dynamic>()),
    ];
  }

  Future<void> answerDaysOff(String id, {required bool yes}) => _client.post(
    '/business-os/time-off/${Uri.encodeComponent(id)}/'
    '${yes ? 'approve' : 'reject'}',
    const <String, dynamic>{},
    headers: _headers,
  );

  Future<LeaveEffect> effect(Person p, {required bool pause}) async =>
      LeaveEffect.fromJson(
        _map(
          _body(
            await _client.get(
              _one(p.id, '/effect?act=${pause ? 'pause' : 'remove'}'),
              headers: _headers,
            ),
          )['effect'],
        ),
      );

  Future<void> setJob(Person p, String role) => _client.patch(
    _one(p.id, '/role'),
    body: {'role': role, 'rightsVersion': ?p.rightsVersion},
    headers: _headers,
  );

  Future<void> setRights(Person p, Set<String> rights) =>
      _client.post(_one(p.id, '/permissions'), {
        'permissions': (rights.toList()..sort()),
        'rightsVersion': ?p.rightsVersion,
      }, headers: _headers);

  Future<void> pause(Person p, {String? reason}) => _client.patch(
    _one(p.id, '/status'),
    body: {'status': 'SUSPENDED', 'reason': ?reason},
    headers: _headers,
  );

  Future<void> resume(Person p) => _client.patch(
    _one(p.id, '/status'),
    body: const {'status': 'ACTIVE'},
    headers: _headers,
  );

  Future<void> remove(Person p, {String? reason}) =>
      _client.deleteWith(_one(p.id), {'reason': ?reason}, headers: _headers);

  Future<void> bringBack(Person p, String role) =>
      _client.post(_one(p.id, '/return'), {'role': role}, headers: _headers);

  /// [amount] in cedis, as typed: "1800" or "15.50".
  Future<void> setPay(
    Person p, {
    required bool hourly,
    required String amount,
  }) => _client.patch(
    _one(p.id),
    body: {
      'payrollType': hourly ? 'HOURLY' : 'SALARY',
      (hourly ? 'hourlyRateGhs' : 'salaryGhs'): amount,
    },
    headers: _headers,
  );

  Future<void> add(String name, String role) => _client.post(_people, {
    'azmId': name.trim(),
    'role': role,
  }, headers: _headers);
}

final peopleApiProvider = Provider.autoDispose.family<PeopleApi, String>(
  (ref, businessId) => PeopleApi(ref.watch(apiClientProvider), businessId),
);

final handsProvider = FutureProvider.autoDispose.family<Hands, String>(
  (ref, id) => ref.watch(peopleApiProvider(id)).hands(),
);

final peopleProvider = FutureProvider.autoDispose.family<List<Person>, String>(
  (ref, id) => ref.watch(peopleApiProvider(id)).people(),
);

final teamWordsProvider = FutureProvider.autoDispose.family<TeamWords, String>(
  (ref, id) => ref.watch(peopleApiProvider(id)).words(),
);

final daysOffWaitingProvider = FutureProvider.autoDispose
    .family<List<DaysOff>, String>(
      (ref, id) => ref.watch(peopleApiProvider(id)).waiting(),
    );
