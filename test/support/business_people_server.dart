// A stand-in for the people routes of AZM-backend (/api/business-os/employees
// and /api/business/me): it answers in the server's own shapes, refuses an
// outdated save as the server does, and keeps what was asked.

import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

typedef Json = Map<String, dynamic>;

/// Jobs and rights, a few of each, in the server's words.
const _jobs = <Json>[
  {
    'role': 'WAITER',
    'label': 'Waiter',
    'sentence': 'Takes orders and serves tables.',
    'suits': ['FOOD_BEVERAGE'],
    'permissions': ['restaurant.floor.view', 'orders.view'],
  },
  {
    'role': 'CASHIER',
    'label': 'Cashier',
    'sentence': 'Takes payments at the counter.',
    'suits': null,
    'permissions': ['orders.view', 'orders.manage'],
  },
  {
    'role': 'ACCOUNTANT',
    'label': 'Accountant',
    'sentence': 'Reads the money and works out pay.',
    'suits': null,
    'permissions': ['orders.view', 'payroll.process'],
  },
  {
    'role': 'HOUSEKEEPER',
    'label': 'Housekeeper',
    'sentence': 'Cleans the rooms.',
    'suits': ['HOSPITALITY'],
    'permissions': ['hotel.housekeeping.view'],
  },
];

const _rights = <Json>[
  {
    'key': 'restaurant.floor.view',
    'label': 'See the tables',
    'group': 'ORDERS',
    'sentence': 'Which tables are taken.',
  },
  {
    'key': 'orders.view',
    'label': 'See orders',
    'group': 'ORDERS',
    'sentence': 'What customers ordered.',
  },
  {
    'key': 'orders.manage',
    'label': 'Work on orders',
    'group': 'ORDERS',
    'sentence': 'Accept, prepare and hand over.',
  },
  {
    'key': 'payroll.process',
    'label': 'Work out pay',
    'group': 'MONEY',
    'sentence': 'Set what people earn.',
  },
  {
    'key': 'hotel.housekeeping.view',
    'label': 'See cleaning',
    'group': 'ROOMS',
    'sentence': 'Which rooms need a clean.',
  },
];

const _groups = <Json>[
  {'id': 'ORDERS', 'label': 'Orders and tables', 'suits': null},
  {
    'id': 'ROOMS',
    'label': 'Rooms',
    'suits': ['HOSPITALITY'],
  },
  {'id': 'MONEY', 'label': 'Money', 'suits': null},
];

Json personJson(
  String id,
  String name, {
  String role = 'WAITER',
  List<String> rights = const ['restaurant.floor.view', 'orders.view'],
  String status = 'ACTIVE',
  bool atWork = false,
}) => {
  'id': id,
  'role': role,
  'status': status,
  'permissions': rights,
  'rightsVersion': 'v1',
  'atWork': atWork,
  'user': {
    'id': id.hashCode & 0xffff,
    'username': name.toLowerCase(),
    'displayName': name,
    'profilePictureUrl': null,
  },
};

class BusinessPeopleServer {
  BusinessPeopleServer(
    List<Json> people, {
    this.owner = true,
    this.rights = const [],
    this.daysOff = const [],
  }) : people = {for (final p in people) p['id'] as String: p};

  final Map<String, Json> people;
  final bool owner;
  final List<String> rights;
  List<Json> daysOff;

  /// Every change asked for: method, path under the people, and what was sent.
  final said = <(String, String, Json)>[];
  final headers = <Map<String, String>>[];

  /// Runs before a request is answered. A response here is the answer.
  Future<http.Response?> Function(http.Request request)? before;

  late final client = ApiClient(client: MockClient(_answer));

  static http.Response json(int status, Json body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json'},
  );
  static http.Response refuse(int status, String code, String message) =>
      json(status, {'success': false, 'code': code, 'message': message});

  Future<http.Response> _answer(http.Request request) async {
    headers.add(request.headers);
    if (await before?.call(request) case final instead?) return instead;
    final path = request.url.path;
    if (path.endsWith('/business/me')) {
      return json(200, {
        'success': true,
        'business': {
          'id': 'b1',
          'businessName': 'Chef Abby Kitchen',
          'category': 'FOOD_BEVERAGE',
        },
        'access': {
          'isOwner': owner,
          'permissions': owner ? ['*'] : rights,
        },
      });
    }
    if (path.endsWith('/permission-templates')) {
      return json(200, {
        'staffRoles': _jobs,
        'rights': _rights,
        'groups': _groups,
      });
    }
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    if (path.contains('/time-off')) {
      if (request.method == 'GET') {
        return json(200, {'success': true, 'requests': daysOff});
      }
      said.add((request.method, path.split('/business-os').last, body));
      final id = path.split('/').reversed.elementAt(1);
      daysOff = [
        for (final r in daysOff)
          if (r['id'] != id) r,
      ];
      return json(200, {'success': true});
    }
    final parts = path.split('/employees').last.split('/');
    final id = parts.length > 1 ? parts[1] : '';
    final act = parts.length > 2 ? parts[2] : '';
    if (request.method == 'GET') {
      if (act == 'effect') {
        final pause = request.url.queryParameters['act'] == 'pause';
        return json(200, {
          'success': true,
          'effect': {
            'keepsShifts': pause,
            'futureShifts': 3,
            'openShift': people[id]!['atWork'],
            'pairedPhones': 1,
            'waitingTimeOff': 0,
            'waitingSwaps': 0,
          },
        });
      }
      return json(200, {'success': true, 'employees': people.values.toList()});
    }
    said.add((request.method, path.split('/employees').last, body));
    if (id.isEmpty) {
      people['new'] = personJson(
        'new',
        body['azmId'] as String,
        role: body['role'] as String,
      );
      return json(201, {'success': true, 'employee': people['new']});
    }
    final row = people[id]!;
    if (body['rightsVersion'] != null &&
        body['rightsVersion'] != row['rightsVersion']) {
      return refuse(409, 'RIGHTS_CHANGED', 'Somebody changed this person.');
    }
    List<String> usual(String role) => [
      ..._jobs.firstWhere((j) => j['role'] == role)['permissions'] as List,
    ].cast();
    people[id] = switch ((request.method, act)) {
      ('PATCH', 'role') || ('POST', 'return') => {
        ...row,
        'role': body['role'],
        'permissions': usual(body['role'] as String),
        'status': 'ACTIVE',
        'rightsVersion': 'v2',
      },
      ('POST', 'permissions') => {
        ...row,
        'permissions': body['permissions'],
        'rightsVersion': 'v2',
      },
      ('PATCH', 'status') => {...row, 'status': body['status']},
      ('PATCH', _) => {
        ...row,
        'payrollType': body['payrollType'],
        'salaryAmountGhs': body['salaryGhs'],
        'hourlyRateGhs': body['hourlyRateGhs'],
      },
      ('DELETE', _) => {...row, 'status': 'TERMINATED', 'atWork': false},
      _ => row,
    };
    return json(200, {'success': true, 'employee': people[id]});
  }
}
