// =============================================================================
// AZAMAN — DEMO: WORK MODE (EMPLOYEE)
//
// The worker hub is reached only by someone the server says is an employee
// (GET /business-os/employees/me). The demo has no employer, so by default it
// answers "not an employee" and Work mode never shows. The demo menu's
// "Work mode (employee)" switch flips [DemoState.workMode]; while it is on,
// these answers make one coherent demo employee with FIVE jobs, one in each
// line of work (Eat, Shop, Stay, Ride, Fuel), at the highest role a business
// can give an employee: General manager (the Owner role cannot be given to
// anyone else). The rights are the backend's General manager template
// (AZM-backend config/permissionTemplates.js), cut to the modules a business
// of that kind has, so each job opens the tools that belong to it.
//
// A call carries ?workplace=<id> once the member picked a job in the hub; with
// none, the first job answers.
//
//   GET  /business-os/employees/my-workplaces    the five jobs
//   GET  /business-os/employees/me               the employee at that job
//   GET  /business/me                            that job's business and rights
//   GET  /business-os/employees/my-dashboard     shift, team, salary, feedback
//   GET  /business-os/employees/my-shifts        the week's shifts
//   GET  /business-os/employees/my-payroll       pay records
//   GET  /business-os/employees/my-earnings      wages and early access
//   GET  /business-os/employees/my-feedback      feedback from the team
//   GET  /business-os/time-off/my-requests       time off
//   GET  /business-os/employees/shifts/open      open shift swaps
//   POST /business-os/employees/time-off         a request, kept for the session
//   POST /business-os/employees/my-ewa-request   an early wage withdrawal
//
// And the tools a job opens (Stay, Eat and Ride; Shop uses the shop handler):
//
//   Stay  GET  /business-os/hotel/front-desk, /business-os/hotel/rooms,
//              /business-os/hotel/housekeeping/mine
//         POST /reservations/:id/checkin-by-id, PATCH /reservations/:id/checkout,
//              /business-os/hotel/housekeeping/:id/take|done
//   Eat   GET  /dine-in/floor, /dine-in/floor/menu, /dine-in/floor/tabs/:id
//   Ride  GET  /business-os/transit/manifests
//         POST /business-os/transit/trips/:id/status
//
// Fuel has no staff tool in the app or the rights list yet, so its job opens
// the shifts, pay, team and time off only. That is stated, not hidden.
//
// Demo only: this file is reached through the demo server alone.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

const _bucketName = 'work';

DateTime _day(int offset, int hour, [int minute = 0]) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset, hour, minute);
}

// ── The rights ──────────────────────────────────────────────────────────────

/// What a General manager holds in any business: people, shifts, pay, orders,
/// money and marketing (backend ROLE_TEMPLATES.GENERAL_MANAGER, common part).
const _commonRights = [
  'locations.manage',
  'audit.view',
  'employees.view',
  'employees.create',
  'employees.update',
  'employees.terminate',
  'employees.permissions',
  'shifts.view',
  'shifts.create',
  'shifts.publish',
  'shifts.update',
  'shifts.delete',
  'shifts.approve_swap',
  'shifts.approve_timeoff',
  'payroll.view',
  'payroll.process',
  'ewa.manage',
  'ewa.approve',
  'feedback.give',
  'feedback.view',
  'invoices.view',
  'invoices.manage',
  'invoices.void',
  'finance.view',
  'finance.export',
  'finance.ledger.manage',
  'marketing.view',
  'marketing.publish',
  'marketing.promotions.manage',
  'reviews.view',
  'reviews.respond',
  'showcase.manage',
  'followers.broadcast',
  'storefront.manage',
  'notifications.view',
  'analytics.view',
];

const _orderRights = [
  'orders.view',
  'orders.manage',
  'orders.refund',
  'reservations.view',
  'reservations.manage',
  'reservations.override_price',
];

const _hotelRights = [
  'hotel.rooms.view',
  'hotel.rooms.manage',
  'hotel.rates.manage',
  'hotel.front_desk.manage',
  'hotel.housekeeping.manage',
  'hotel.housekeeping.inspect',
  'hotel.guests.view',
];

const _restaurantRights = [
  'restaurant.menu.view',
  'restaurant.menu.manage',
  'restaurant.tables.manage',
  'restaurant.kitchen.view',
  'restaurant.kitchen.manage',
  'restaurant.inventory.view',
  'restaurant.inventory.manage',
  'restaurant.dinein.manage',
];

const _transitRights = [
  'transit.fleet.view',
  'transit.fleet.manage',
  'transit.trips.view',
  'transit.trips.manage',
  'transit.drivers.manage',
  'transit.manifests.view',
  'transit.manifests.manage',
  'transit.cargo.view',
  'transit.cargo.manage',
  'transit.maintenance.manage',
];

const _retailRights = [
  'retail.view',
  'retail.manage',
  'products.photos.manage',
];

// ── The five jobs ───────────────────────────────────────────────────────────

class _Job {
  const _Job({
    required this.id,
    required this.name,
    required this.vertical,
    required this.category,
    required this.title,
    required this.department,
    required this.rights,
    required this.team,
    required this.shiftLabels,
    required this.salary,
  });

  final String id;
  final String name;
  final String vertical;
  final String category;
  final String title;
  final String department;
  final List<String> rights;
  final List<(String, String, String)> team;
  final List<String> shiftLabels;
  final double salary;

  String get bizId => 'biz-$id';
}

const _jobs = <_Job>[
  _Job(
    id: 'eat',
    name: "Chef Abby's",
    vertical: 'Eat',
    category: 'FOOD_BEVERAGE',
    title: 'General manager',
    department: 'Restaurant',
    rights: [..._commonRights, ..._orderRights, ..._restaurantRights],
    team: [
      ('Abena Owusu', 'WAITER', 'Floor'),
      ('Kwesi Mensah', 'CHEF', 'Kitchen'),
      ('Efua Boateng', 'WAITER', 'Floor'),
    ],
    shiftLabels: ['Lunch service', 'Lunch and dinner', 'Dinner service'],
    salary: 3800,
  ),
  _Job(
    id: 'shop',
    name: 'Madina Mart',
    vertical: 'Shop',
    category: 'RETAIL',
    title: 'General manager',
    department: 'Store',
    rights: [..._commonRights, ..._orderRights, ..._retailRights],
    team: [
      ('Yaw Darko', 'STAFF', 'Till'),
      ('Ama Sarpong', 'STAFF', 'Stock'),
      ('Kojo Adjei', 'STAFF', 'Pickups'),
    ],
    shiftLabels: ['Opening', 'Day', 'Closing'],
    salary: 3400,
  ),
  _Job(
    id: 'stay',
    name: 'Labadi Beach Suites',
    vertical: 'Stay',
    category: 'HOSPITALITY',
    title: 'General manager',
    department: 'Hotel',
    rights: [..._commonRights, ..._orderRights, ..._hotelRights],
    team: [
      ('Naa Lamptey', 'RECEPTIONIST', 'Front desk'),
      ('Esi Quaye', 'HOUSEKEEPER', 'Rooms'),
      ('Papa Ofori', 'CONCIERGE', 'Lobby'),
    ],
    shiftLabels: ['Morning', 'Day', 'Night'],
    salary: 4200,
  ),
  _Job(
    id: 'ride',
    name: 'Accra Coach Lines',
    vertical: 'Ride',
    category: 'LOGISTICS',
    title: 'General manager',
    department: 'Operations',
    rights: [..._commonRights, ..._orderRights, ..._transitRights],
    team: [
      ('Kofi Antwi', 'DRIVER', 'Accra to Kumasi'),
      ('Adwoa Frimpong', 'STAFF', 'Counter'),
      ('Nii Tetteh', 'DRIVER', 'Accra to Cape Coast'),
    ],
    shiftLabels: ['Early trips', 'Day', 'Evening trips'],
    salary: 3900,
  ),
  _Job(
    id: 'fuel',
    name: 'Tema Fuel Stop',
    vertical: 'Fuel',
    category: 'OTHER',
    title: 'General manager',
    department: 'Forecourt',
    rights: [..._commonRights, ..._orderRights],
    team: [
      ('Kwame Asare', 'STAFF', 'Pumps 1-4'),
      ('Akosua Danso', 'STAFF', 'Shop till'),
      ('Fiifi Ansah', 'SECURITY', 'Forecourt'),
    ],
    shiftLabels: ['Morning pumps', 'Day', 'Night pumps'],
    salary: 3600,
  ),
];

_Job _jobFor(DemoCall call) {
  final id = call.query['workplace'];
  return _jobs.firstWhere((j) => j.id == id, orElse: () => _jobs.first);
}

// ── The employee ────────────────────────────────────────────────────────────

Map<String, dynamic> _business(_Job j) => {
  'id': j.bizId,
  'bizId': 'AZB-${j.id.toUpperCase()}01',
  'businessName': j.name,
  'category': j.category,
  'logoUrl': null,
  'kybStatus': 'VERIFIED',
  'isVerified': true,
  'createdAt': DateTime(2024, 6, 1).toIso8601String(),
  'user': {'id': 900},
};

Map<String, dynamic> _employee(_Job j) => {
  'id': 'emp-${j.id}',
  'businessProfileId': j.bizId,
  'userId': 'demo-user',
  'role': 'MANAGER',
  'status': 'ACTIVE',
  'title': j.title,
  'department': j.department,
  'payrollType': 'SALARY',
  'salaryAmount': j.salary,
  'paymentPreference': 'AZAMAN_BALANCE',
  'accruedWages': j.salary * 0.47,
  'withdrawnEarly': 200.0,
  'ewaEligible': true,
  'hireDate': DateTime(2025, 3, 3).toIso8601String(),
  'lateCount': 0,
  'totalShifts': 142,
  'totalHours': 1086.5,
  'createdAt': DateTime(2025, 3, 3).toIso8601String(),
  'businessProfile': {
    'businessName': j.name,
    'category': j.category,
    'logoUrl': null,
  },
  'user': {'username': 'kofi'},
};

Map<String, dynamic> _shift(
  _Job j,
  String id,
  int dayOffset,
  int startHour,
  int endHour,
  String status,
  String label,
) => {
  'id': '${j.id}-$id',
  'businessProfileId': j.bizId,
  'employeeId': 'emp-${j.id}',
  'shiftDate': _day(dayOffset, 0).toIso8601String(),
  'startTime': _day(dayOffset, startHour).toIso8601String(),
  'endTime': _day(dayOffset, endHour).toIso8601String(),
  'status': status,
  'shiftLabel': label,
  'breakMinutes': 30,
  'isLate': false,
};

List<Map<String, dynamic>> _shifts(_Job j) => [
  _shift(j, 's1', -2, 8, 16, 'CLOCKED_OUT', j.shiftLabels[0]),
  _shift(j, 's2', -1, 8, 16, 'CLOCKED_OUT', j.shiftLabels[0]),
  _shift(j, 's3', 1, 10, 18, 'SCHEDULED', j.shiftLabels[1]),
  _shift(j, 's4', 2, 14, 22, 'SCHEDULED', j.shiftLabels[2]),
  _shift(j, 's5', 4, 8, 16, 'SCHEDULED', j.shiftLabels[0]),
];

List<Map<String, dynamic>> _payroll(_Job j) => [
  for (final (i, month) in const ['November', 'October', 'September'].indexed)
    {
      'id': 'pay-${j.id}-${i + 1}',
      'employeeId': 'emp-${j.id}',
      'period': '$month 2026',
      'grossAmount': j.salary,
      'netAmount': j.salary - 220 - i * 40,
      'ewaDeducted': i == 0 ? 200.0 : 160.0,
      'feeDeducted': 20.0,
      'status': 'PROCESSED',
      'processedAt': DateTime(2026, 11 - i, 28).toIso8601String(),
      'createdAt': DateTime(2026, 11 - i, 27).toIso8601String(),
    },
];

List<Map<String, dynamic>> _feedback() => [
  {
    'id': 'fb-1',
    'rating': 5,
    'tags': ['Great with guests', 'On time'],
    'comment': 'Kept a full day running without missing a beat.',
    'isAnonymous': false,
    'giverEmployee': {
      'user': {'username': 'abena'},
    },
    'createdAt': _day(-3, 18).toIso8601String(),
  },
  {
    'id': 'fb-2',
    'rating': 4,
    'tags': ['Team player'],
    'comment': 'Covered a shift at short notice.',
    'isAnonymous': true,
    'createdAt': _day(-9, 18).toIso8601String(),
  },
];

List<Map<String, dynamic>> _timeOff(_Job j, DemoState state) => [
  {
    'id': 'to-${j.id}-1',
    'employeeId': 'emp-${j.id}',
    'type': 'VACATION',
    'startDate': _day(21, 0).toIso8601String(),
    'endDate': _day(25, 0).toIso8601String(),
    'reason': 'Family visit in Kumasi',
    'status': 'APPROVED',
    'managerNote': 'Enjoy. Cover is arranged.',
    'createdAt': _day(-6, 10).toIso8601String(),
  },
  {
    'id': 'to-${j.id}-2',
    'employeeId': 'emp-${j.id}',
    'type': 'PERSONAL',
    'startDate': _day(40, 0).toIso8601String(),
    'endDate': _day(41, 0).toIso8601String(),
    'reason': 'Appointment',
    'status': 'PENDING',
    'createdAt': _day(-1, 9).toIso8601String(),
  },
  for (final v in state.bucket(_bucketName).entries)
    if (v.key.startsWith('timeoff-${j.id}-') && v.value is Map)
      Map<String, dynamic>.from(v.value as Map),
];

Map<String, dynamic> _dashboard(_Job j) => {
  'employee': _employee(j),
  'nextShift': _shift(j, 's3', 1, 10, 18, 'SCHEDULED', j.shiftLabels[1]),
  'currentShift': null,
  'teamOnDuty': [
    for (final (name, role, label) in j.team)
      {'name': name, 'role': role, 'shiftLabel': label},
  ],
  'upcomingTeam': {
    'name': j.team.last.$1,
    'role': j.team.last.$2,
    'shiftLabel': j.shiftLabels[2],
  },
  'salaryInfo': {
    'type': 'SALARY',
    'monthlySalary': j.salary,
    'expectedAccrued': j.salary * 0.47,
    'netAccrued': j.salary * 0.47 - 100,
    'daysUntilPayday': 12,
    'payday': _day(12, 0).toIso8601String(),
  },
  'ewaAvailable': 460.0,
  'recentFeedback': _feedback(),
};

// ── Stay: front desk, rooms, housekeeping ───────────────────────────────────

Map<String, dynamic> _room(
  String id,
  String number,
  int floor,
  String status,
) => {
  'id': id,
  'roomNumber': number,
  'floor': floor,
  'status': status,
  'roomType': floor == 3 ? 'Suite' : 'Double',
};

Map<String, dynamic> _stay(
  String id,
  String status,
  String guest,
  Map<String, dynamic> room,
  int startOffset,
  int endOffset,
) => {
  'id': id,
  'status': status,
  'reservationRef': 'RSV-${id.toUpperCase()}',
  'customer': {'username': guest},
  'startDatetime': _day(startOffset, 14).toIso8601String(),
  'endDatetime': _day(endOffset, 11).toIso8601String(),
  'partySize': 2,
  'room': room,
};

Map<String, dynamic> _frontDesk(DemoState state) {
  final b = state.bucket(_bucketName);
  String statusOf(String id, String fallback) =>
      (b['stay-$id'] as String?) ?? fallback;
  final stays = [
    _stay(
      's11',
      statusOf('s11', 'CONFIRMED'),
      'ama.k',
      _room('r-204', '204', 2, 'AVAILABLE'),
      0,
      3,
    ),
    _stay(
      's12',
      statusOf('s12', 'CONFIRMED'),
      'kojo.m',
      _room('r-305', '305', 3, 'AVAILABLE'),
      0,
      2,
    ),
    _stay(
      's13',
      statusOf('s13', 'CHECKED_IN'),
      'yaa.a',
      _room('r-112', '112', 1, 'OCCUPIED'),
      -1,
      0,
    ),
    _stay(
      's14',
      statusOf('s14', 'CHECKED_IN'),
      'nana.b',
      _room('r-118', '118', 1, 'OCCUPIED'),
      -2,
      2,
    ),
  ];
  bool is_(Map<String, dynamic> s, String st) => s['status'] == st;
  return {
    'overview': {
      'arrivalList': [
        for (final s in stays)
          if (is_(s, 'CONFIRMED')) s,
      ],
      'departureList': [
        for (final s in stays)
          if (s['id'] == 's13' && is_(s, 'CHECKED_IN')) s,
      ],
      'inHouseList': [
        for (final s in stays)
          if (is_(s, 'CHECKED_IN')) s,
      ],
      'availableRooms': 9,
    },
  };
}

Map<String, dynamic> _housekeeping(DemoState state) {
  final b = state.bucket(_bucketName);
  Map<String, dynamic> task(
    String id,
    String type,
    Map<String, dynamic> room,
    String status, {
    bool mine = false,
    int priority = 5,
    String? description,
  }) => {
    'id': id,
    'taskType': type,
    'status': (b['hk-$id'] as String?) ?? status,
    'priority': priority,
    'mine': mine || b['hk-$id'] == 'IN_PROGRESS',
    'forGuest': false,
    'description': description,
    'room': room,
  };
  final all = [
    task(
      't1',
      'CHECKOUT_CLEAN',
      _room('r-112', '112', 1, 'DIRTY'),
      'PENDING',
      priority: 2,
      description: 'Guest checked out at 11:00',
    ),
    task(
      't2',
      'DAILY_REFRESH',
      _room('r-305', '305', 3, 'AVAILABLE'),
      'PENDING',
    ),
    task(
      't3',
      'DEEP_CLEAN',
      _room('r-204', '204', 2, 'DIRTY'),
      'IN_PROGRESS',
      mine: true,
    ),
    task(
      't4',
      'CHECKOUT_CLEAN',
      _room('r-101', '101', 1, 'AVAILABLE'),
      'COMPLETED',
    ),
  ];
  bool done(Map<String, dynamic> t) =>
      t['status'] == 'COMPLETED' || t['status'] == 'INSPECTED';
  return {
    'data': {
      'mine': [
        for (final t in all)
          if (!done(t) && t['mine'] == true) t,
      ],
      'open': [
        for (final t in all)
          if (!done(t) && t['mine'] != true) t,
      ],
      'doneToday': [
        for (final t in all)
          if (done(t)) t,
      ],
    },
  };
}

// ── Eat: the floor ──────────────────────────────────────────────────────────

Map<String, dynamic> _line(
  String id,
  String name,
  int qty,
  String state,
  String total,
) => {
  'tabItemId': id,
  'name': name,
  'quantity': qty,
  'kitchenState': state,
  'lineTotalGhs': total,
};

Map<String, dynamic> _floorTable(
  String tabId,
  String label,
  String guest,
  int guests,
  String total,
  List<Map<String, dynamic>> lines, {
  bool mine = true,
  List<Map<String, dynamic>> ready = const [],
}) => {
  'tabId': tabId,
  'status': 'OPEN',
  'table': {'id': 'tbl-$tabId', 'label': label},
  'customer': {'username': guest},
  'guestCount': guests,
  'openedAt': DateTime.now()
      .subtract(const Duration(minutes: 42))
      .toIso8601String(),
  'openedVia': 'WAITER',
  'totalGhs': total,
  'mine': mine,
  'waiter': {'id': 1, 'username': 'kofi', 'role': 'MANAGER'},
  'lines': lines,
  'tickets': const [],
  'readyItems': ready,
  'counts': {'awaitingConfirmation': 0, 'inKitchen': 2},
};

Map<String, dynamic> _floor() {
  final tables = [
    _floorTable('tab-1', 'Table 4', 'ama.k', 3, '212.00', [
      _line('l1', 'Jollof rice with chicken', 2, 'SERVED', '120.00'),
      _line('l2', 'Grilled tilapia', 1, 'PREPARING', '92.00'),
    ]),
    _floorTable(
      'tab-2',
      'Table 7',
      'Walk-in',
      2,
      '98.00',
      [_line('l3', 'Waakye special', 2, 'READY', '98.00')],
      ready: [
        {
          'orderId': 'ord-7',
          'itemId': 'it-7',
          'tabItemId': 'l3',
          'name': 'Waakye special',
          'quantity': 2,
        },
      ],
    ),
  ];
  return {
    'floor': {
      'me': {'userId': 1},
      'canAssign': true,
      'tables': tables,
      'freeTables': [
        {'id': 'tbl-5', 'label': 'Table 5', 'seats': 4},
        {'id': 'tbl-9', 'label': 'Table 9', 'seats': 6},
      ],
      'waiters': [
        {'id': 1, 'username': 'kofi', 'role': 'MANAGER'},
        {'id': 2, 'username': 'efua', 'role': 'WAITER'},
      ],
    },
  };
}

Map<String, dynamic> _floorMenu() => {
  'menu': {
    'sections': [
      {
        'id': 'mains',
        'name': 'Mains',
        'dishes': [
          {
            'id': 'd1',
            'name': 'Jollof rice with chicken',
            'sectionId': 'mains',
            'priceGhs': '60.00',
          },
          {
            'id': 'd2',
            'name': 'Grilled tilapia',
            'sectionId': 'mains',
            'priceGhs': '92.00',
          },
          {
            'id': 'd3',
            'name': 'Waakye special',
            'sectionId': 'mains',
            'priceGhs': '49.00',
            'soldOut': true,
          },
        ],
      },
    ],
  },
};

// ── Ride: today's trips ─────────────────────────────────────────────────────

Map<String, dynamic> _passenger(
  String id,
  String name,
  String azId,
  List<(String, String)> seats, {
  required bool paid,
  bool boarded = false,
}) => {
  'id': id,
  'bookingRef': 'BK-${id.toUpperCase()}',
  'status': 'CONFIRMED',
  'passenger': {'displayName': name, 'azamanId': azId},
  'seats': [
    for (final (seat, who) in seats) {'seatId': seat, 'passengerName': who},
  ],
  'paid': paid,
  'boardedHere': boarded,
};

Map<String, dynamic> _manifests(DemoState state) {
  final b = state.bucket(_bucketName);
  String statusOf(String id, String fallback) =>
      (b['trip-$id'] as String?) ?? fallback;
  return {
    'manifests': [
      {
        'trip': {
          'id': 'trip-a',
          'routeName': 'Accra to Kumasi',
          'origin': 'Accra Kaneshie',
          'destination': 'Kumasi Kejetia',
          'departureAt': _day(0, 7, 30).toUtc().toIso8601String(),
          'status': statusOf('trip-a', 'BOARDING'),
        },
        'passengers': [
          _passenger(
            'p1',
            'Ama Kyei',
            'AZM-3301',
            [('A1', 'Ama Kyei')],
            paid: true,
            boarded: true,
          ),
          _passenger('p2', 'Kojo Boateng', 'AZM-4410', [
            ('A2', 'Kojo Boateng'),
            ('A3', 'Esi Boateng'),
          ], paid: true),
          _passenger('p3', 'Yaa Frimpong', 'AZM-5502', [
            ('B1', 'Yaa Frimpong'),
          ], paid: false),
        ],
      },
      {
        'trip': {
          'id': 'trip-b',
          'routeName': 'Accra to Cape Coast',
          'origin': 'Accra Kaneshie',
          'destination': 'Cape Coast',
          'departureAt': _day(0, 13).toUtc().toIso8601String(),
          'status': statusOf('trip-b', 'SCHEDULED'),
        },
        'passengers': [
          _passenger('p4', 'Nii Armah', 'AZM-6603', [
            ('A1', 'Nii Armah'),
          ], paid: true),
          _passenger('p5', 'Akua Sarpong', 'AZM-7704', [
            ('A2', 'Akua Sarpong'),
          ], paid: true),
        ],
      },
    ],
  };
}

// ── The handler ─────────────────────────────────────────────────────────────

DemoReply? workHandler(DemoCall call) {
  final state = DemoState.instance;
  final path = call.path;
  final isWorkerPath =
      path.startsWith('/business-os/employees/') ||
      path == '/business-os/time-off/my-requests';

  if (!state.workMode) {
    // Not an employee: the answer the real server gives a customer.
    if (path == '/business-os/employees/me') {
      return DemoReply.ok({'success': true, 'employee': null});
    }
    return null;
  }

  final job = _jobFor(call);
  final get = call.method == 'GET';

  if (get && path == '/business-os/employees/my-workplaces') {
    return DemoReply.ok({
      'success': true,
      'workplaces': [
        for (final j in _jobs)
          {
            'id': j.id,
            'businessName': j.name,
            'vertical': j.vertical,
            'roleLabel': j.title,
          },
      ],
    });
  }

  // The staff view of "my business": the employer, and what the member may do.
  if (get && path == '/business/me') {
    return DemoReply.ok({
      'success': true,
      'business': _business(job),
      'access': {'isOwner': false, 'permissions': job.rights},
    });
  }

  if (get) {
    switch (path) {
      case '/business-os/employees/me':
        return DemoReply.ok({'success': true, 'employee': _employee(job)});
      case '/business-os/employees/my-dashboard':
        return DemoReply.ok({'success': true, 'dashboard': _dashboard(job)});
      case '/business-os/employees/my-shifts':
        return DemoReply.ok({'success': true, 'shifts': _shifts(job)});
      case '/business-os/employees/my-payroll':
        return DemoReply.ok({'success': true, 'records': _payroll(job)});
      case '/business-os/employees/my-earnings':
        return DemoReply.ok({
          'success': true,
          'ewaAvailable': 460.0,
          'accruedWages': job.salary * 0.47,
          'withdrawnEarly': 200.0,
          'ewaEligible': true,
          'ewaHistory': const [],
        });
      case '/business-os/employees/my-feedback':
        return DemoReply.ok({'success': true, 'feedback': _feedback()});
      case '/business-os/time-off/my-requests':
        return DemoReply.ok({
          'success': true,
          'requests': _timeOff(job, state),
        });
      case '/business-os/employees/shifts/open':
        return DemoReply.ok({'success': true, 'swaps': const []});
      // Stay
      case '/business-os/hotel/front-desk':
        return DemoReply.ok({'success': true, ..._frontDesk(state)});
      case '/business-os/hotel/rooms':
        return DemoReply.ok({
          'success': true,
          'rooms': [
            _room('r-204', '204', 2, 'AVAILABLE'),
            _room('r-305', '305', 3, 'AVAILABLE'),
            _room('r-310', '310', 3, 'AVAILABLE'),
          ],
        });
      case '/business-os/hotel/housekeeping/mine':
        return DemoReply.ok({'success': true, ..._housekeeping(state)});
      // Eat
      case '/dine-in/floor':
        return DemoReply.ok({'success': true, ..._floor()});
      case '/dine-in/floor/menu':
        return DemoReply.ok({'success': true, ..._floorMenu()});
      // Ride
      case '/business-os/transit/manifests':
        return DemoReply.ok({'success': true, ..._manifests(state)});
    }
    final tab = RegExp(r'^/dine-in/floor/tabs/([^/]+)$').firstMatch(path);
    if (tab != null) {
      final tables = (_floor()['floor'] as Map)['tables'] as List;
      final hit = tables.cast<Map<String, dynamic>>().where(
        (t) => t['tabId'] == tab.group(1),
      );
      if (hit.isNotEmpty) {
        return DemoReply.ok({'success': true, 'table': hit.first});
      }
    }
  }

  final b = state.bucket(_bucketName);

  if (call.method == 'POST' && path == '/business-os/employees/time-off') {
    final id = 'timeoff-${job.id}-${b.length + 1}';
    b[id] = {
      'id': id,
      'employeeId': 'emp-${job.id}',
      'type': call.body['type']?.toString() ?? 'PERSONAL',
      'startDate': call.body['startDate']?.toString(),
      'endDate': call.body['endDate']?.toString(),
      'reason': call.body['reason']?.toString(),
      'status': 'PENDING',
      'createdAt': DateTime.now().toIso8601String(),
    };
    state.poke();
    return const DemoReply.created({'success': true});
  }
  if (call.method == 'POST' &&
      path == '/business-os/employees/my-ewa-request') {
    return const DemoReply.ok({'success': true});
  }

  // Stay: check in and out, take and finish a room.
  final checkIn = RegExp(r'^/reservations/([^/]+)/checkin-by-id$');
  if (call.method == 'POST' && checkIn.hasMatch(path)) {
    b['stay-${checkIn.firstMatch(path)!.group(1)}'] = 'CHECKED_IN';
    state.poke();
    return const DemoReply.ok({'success': true, 'paymentHeld': false});
  }
  final checkOut = RegExp(r'^/reservations/([^/]+)/checkout$');
  if (call.method == 'PATCH' && checkOut.hasMatch(path)) {
    b['stay-${checkOut.firstMatch(path)!.group(1)}'] = 'CHECKED_OUT';
    state.poke();
    return const DemoReply.ok({'success': true});
  }
  final hk = RegExp(
    r'^/business-os/hotel/housekeeping/([^/]+)/(take|done)$',
  ).firstMatch(path);
  if (call.method == 'POST' && hk != null) {
    final done = hk.group(2) == 'done';
    b['hk-${hk.group(1)}'] = done ? 'COMPLETED' : 'IN_PROGRESS';
    state.poke();
    return DemoReply.ok({
      'success': true,
      'data': {
        'id': hk.group(1),
        'taskType': 'CHECKOUT_CLEAN',
        'status': done ? 'COMPLETED' : 'IN_PROGRESS',
        'priority': 5,
        'mine': true,
        'forGuest': false,
      },
    });
  }

  // Ride: a status tap on a trip.
  final trip = RegExp(
    r'^/business-os/transit/trips/([^/]+)/status$',
  ).firstMatch(path);
  if (call.method == 'POST' && trip != null) {
    b['trip-${trip.group(1)}'] = call.body['status']?.toString();
    state.poke();
    return const DemoReply.ok({'success': true, 'passengersTold': 3});
  }

  // Everything else a worker path asks and nothing here knows.
  if (isWorkerPath) return null;
  return null;
}
