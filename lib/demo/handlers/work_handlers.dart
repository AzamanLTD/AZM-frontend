// =============================================================================
// AZAMAN — DEMO: WORK MODE (EMPLOYEE)
//
// The worker hub is reached only by someone the server says is an employee
// (GET /business-os/employees/me). The demo has no employer, so by default it
// answers "not an employee" and Work mode never shows. The Developer options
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
import 'package:azaman/models/business_models.dart' show BusinessProfile;
import 'package:azaman/services/business_service.dart' show StaffAccess;
import 'package:azaman/demo/handlers/work_eat_handlers.dart';
import 'package:azaman/demo/handlers/work_fuel_handlers.dart';
import 'package:azaman/demo/handlers/work_ride_handlers.dart';
import 'package:azaman/demo/handlers/work_shop_handlers.dart';
import 'package:azaman/demo/handlers/work_stay_handlers.dart';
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

const _storeOrderRights = ['orders.view', 'orders.manage', 'orders.refund'];

const _orderRights = [
  ..._storeOrderRights,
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

// PROPOSED keys: the backend has no fuel permissions yet (see
// work_fuel_handlers.dart). Demo only.
const _fuelRights = [
  'fuel.pumps.attend',
  'fuel.sales.view',
  'fuel.shifts.manage',
  'fuel.reconcile',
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
    this.today,
    this.device,
    this.theme,
    this.staffTitle = 'Staff',
    this.staffRights = const [],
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

  /// Today's scheduled shift as (start hour, end hour, label), or null for a
  /// job with no shift today (staff may still clock in there).
  final (int, int, String)? today;

  /// Whether the workplace has a presence device: true, false, or null for
  /// "the server does not say".
  final bool? device;

  /// The business's own Work colour; null keeps Seal blue.
  final String? theme;

  /// The same member as plain staff (Work role: Staff in Developer options).
  final String staffTitle;
  final List<String> staffRights;

  String get bizId => 'biz-$id';

  bool get highest => title == 'General manager';

  /// This job held as plain staff, with only that role's rights.
  _Job asStaff() => _Job(
    id: id,
    name: name,
    vertical: vertical,
    category: category,
    title: staffTitle,
    department: department,
    rights: staffRights,
    team: team,
    shiftLabels: shiftLabels,
    salary: salary * 0.4,
    today: today,
    device: device,
    theme: theme,
    staffTitle: staffTitle,
    staffRights: staffRights,
  );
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
    today: (8, 16, 'Lunch service'),
    device: true,
    staffTitle: 'Waiter',
    staffRights: [
      'shifts.view',
      'feedback.give',
      'notifications.view',
      'orders.view',
      'restaurant.menu.view',
      'restaurant.kitchen.view',
      'restaurant.dinein.manage',
    ],
  ),
  _Job(
    id: 'shop',
    name: 'Madina Mart',
    vertical: 'Shop',
    category: 'RETAIL',
    title: 'General manager',
    department: 'Store',
    rights: [..._commonRights, ..._storeOrderRights, ..._retailRights],
    team: [
      ('Yaw Darko', 'STAFF', 'Till'),
      ('Ama Sarpong', 'STAFF', 'Stock'),
      ('Kojo Adjei', 'STAFF', 'Pickups'),
    ],
    shiftLabels: ['Opening', 'Day', 'Closing'],
    salary: 3400,
    // No shift today and no presence device: clock-in still works.
    today: null,
    device: false,
    staffTitle: 'Cashier',
    staffRights: [
      'shifts.view',
      'feedback.give',
      'notifications.view',
      'orders.view',
      'orders.manage',
      'retail.view',
    ],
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
    today: (14, 22, 'Day'),
    device: true,
    theme: '#0E8A8A',
    staffTitle: 'Receptionist',
    staffRights: [
      'shifts.view',
      'feedback.give',
      'notifications.view',
      'reservations.view',
      'reservations.manage',
      'hotel.rooms.view',
      'hotel.guests.view',
      'hotel.front_desk.manage',
    ],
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
    today: (6, 14, 'Early trips'),
    device: true,
    theme: '#1F8A4C',
    staffTitle: 'Counter clerk',
    staffRights: [
      'shifts.view',
      'feedback.give',
      'notifications.view',
      'transit.trips.view',
      'transit.manifests.view',
      'transit.manifests.manage',
    ],
  ),
  _Job(
    id: 'fuel',
    name: 'Tema Fuel Stop',
    vertical: 'Fuel',
    category: 'OTHER',
    title: 'General manager',
    department: 'Forecourt',
    rights: [..._commonRights, ..._orderRights, ..._fuelRights],
    team: [
      ('Kwame Asare', 'STAFF', 'Pumps 1-4'),
      ('Akosua Danso', 'STAFF', 'Shop till'),
      ('Fiifi Ansah', 'SECURITY', 'Forecourt'),
    ],
    shiftLabels: ['Morning pumps', 'Day', 'Night pumps'],
    salary: 3600,
    today: (6, 14, 'Morning pumps'),
    // The server does not say whether this station has a device.
    device: null,
    theme: '#C4501B',
    staffTitle: 'Pump attendant',
    staffRights: [
      'shifts.view',
      'feedback.give',
      'notifications.view',
      'orders.view',
      'fuel.pumps.attend',
      'fuel.sales.view',
      'fuel.shifts.manage',
    ],
  ),
];

List<_Job> _heldJobs() => DemoState.instance.workStaffRole
    ? [for (final j in _jobs) j.asStaff()]
    : _jobs;

_Job _jobFor(DemoCall call) {
  final id = call.query['workplace'];
  final all = _heldJobs();
  return all.firstWhere((j) => j.id == id, orElse: () => all.first);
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
  'role': j.highest ? 'MANAGER' : 'STAFF',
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

/// Today's row in the member's own week: live while clocked in, scheduled
/// before the clock-in, finished after the clock-out.
Map<String, dynamic>? _todayRow(_Job j, DemoState state) {
  final live = _currentShift(j, state);
  if (live != null) return live;
  final t = j.today;
  if (t == null) return null;
  final c = _clock(state, j);
  return _shift(
    j,
    'today',
    0,
    t.$1,
    t.$2,
    c != null && c['outAt'] != null ? 'CLOCKED_OUT' : 'SCHEDULED',
    t.$3,
  );
}

List<Map<String, dynamic>> _shifts(_Job j, DemoState state) => [
  ?_todayRow(j, state),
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
      'currency': 'GHS',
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

Map<String, dynamic> _dashboard(_Job j, DemoState state) => {
  'employee': _employee(j),
  'nextShift': _shift(j, 's3', 1, 10, 18, 'SCHEDULED', j.shiftLabels[1]),
  'currentShift': _currentShift(j, state),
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
    'currency': 'GHS',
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

String _arrivalRoomStatus(DemoState state, String id) {
  final bucket = state.bucket(_bucketName);
  if (bucket['stay-$id'] == 'CHECKED_IN') return 'OCCUPIED';
  if (id == 's11' && bucket['hk-t3'] != 'COMPLETED') return 'CLEANING';
  return 'AVAILABLE';
}

Map<String, dynamic> _frontDesk(DemoState state) {
  final b = state.bucket(_bucketName);
  String statusOf(String id, String fallback) =>
      (b['stay-$id'] as String?) ?? fallback;
  final stays = [
    _stay(
      's11',
      statusOf('s11', 'CONFIRMED'),
      'ama.k',
      _room('r-204', '204', 2, _arrivalRoomStatus(state, 's11')),
      0,
      3,
    ),
    _stay(
      's12',
      statusOf('s12', 'CONFIRMED'),
      'kojo.m',
      _room('r-305', '305', 3, _arrivalRoomStatus(state, 's12')),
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

/// Requests that wait for the hotel's answer: nights, and a room for the day.
List<Map<String, dynamic>> _stayAsks(DemoState state) {
  final b = state.bucket(_bucketName);
  Map<String, dynamic> ask(
    String id,
    String guest,
    Map<String, dynamic> when,
    String priceGhs, {
    String? note,
  }) => {
    'id': id,
    'reservationRef': 'RSV-$id',
    'status': 'PENDING',
    ...when,
    'partySize': 2,
    'guest': {'name': guest, 'hasAzaman': true},
    'room': {'id': 'r-310', 'roomNumber': '310', 'roomType': 'DELUXE'},
    'amountGhs': priceGhs,
    'note': note,
    'waitingFor': b['offer-$id'] == null ? 'BUSINESS' : 'GUEST',
    'answerBy': _day(1, 12).toUtc().toIso8601String(),
    'otherDates': b['offer-$id'],
  };
  return [
    if (b['answered-res-demo-ask-1'] == null)
      ask(
        'res-demo-ask-1',
        'efua.s',
        {
          'kind': 'NIGHT',
          'startDatetime': _day(4, 14).toUtc().toIso8601String(),
          'endDatetime': _day(6, 11).toUtc().toIso8601String(),
        },
        '900.00',
        note: 'We arrive late, after 21:00.',
      ),
    if (b['answered-res-demo-ask-2'] == null)
      ask('res-demo-ask-2', 'kwame.o', {
        'kind': 'DAY',
        'from': '09:00',
        'until': '17:00',
        'startDatetime': _day(2, 9).toUtc().toIso8601String(),
        'endDatetime': _day(2, 17).toUtc().toIso8601String(),
      }, '250.00'),
  ];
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
    'businessProfileId': 'stay',
    'roomId': room['id'],
    'completedAt':
        b['hk-time-$id'] ??
        (status == 'COMPLETED' ? _day(0, 9).toUtc().toIso8601String() : null),
    if (b['hk-reason-$id'] != null) ...{
      'needsRework': true,
      'inspectionReason': b['hk-reason-$id'],
    } else if (id == 't3' && b['hk-t3'] == null) ...{
      'needsRework': true,
      'inspectionReason': 'Replace the hand towels by the sink.',
    },
    'description': description,
    'room': room,
  };
  final all = [
    task(
      't1',
      'CHECKOUT_CLEAN',
      _room('r-110', '110', 1, 'DIRTY'),
      'PENDING',
      priority: 2,
      description: 'Guest checked out at 11:00',
    ),
    task(
      't2',
      'DAILY_REFRESH',
      _room('r-308', '308', 3, 'OCCUPIED'),
      'PENDING',
    ),
    task(
      't3',
      'DEEP_CLEAN',
      _room('r-204', '204', 2, _arrivalRoomStatus(state, 's11')),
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

// ── Clock-in, today's numbers and open items ────────────────────────────────
//
// The demo server plays the part of the employer's server: it records the
// clock-in, answers with ITS time, and reports the shift while it is open. The
// answers for open items, today's numbers, announcements and the shift
// summary follow the PROPOSED contract in lib/work/work_session.dart; the real
// backend has no such routes yet, so a real server leaves those parts as "—".

Map<String, Object?>? _clock(DemoState s, _Job j) {
  final v = s.bucket(_bucketName)['clock-${j.id}'];
  return v is Map ? Map<String, Object?>.from(v) : null;
}

bool _isIn(Map<String, Object?>? c) => c != null && c['outAt'] == null;

/// Today's scheduled shift as the workplaces list reports it. Gone once the
/// member has clocked out of it.
Map<String, dynamic>? _todayShift(_Job j, DemoState s) {
  final t = j.today;
  if (t == null) return null;
  final c = _clock(s, j);
  if (c != null && c['outAt'] != null) return null;
  return {
    'id': '${j.id}-today',
    'startTime': _day(0, t.$1).toIso8601String(),
    'endTime': _day(0, t.$2).toIso8601String(),
    'shiftLabel': t.$3,
  };
}

Map<String, dynamic>? _currentShift(_Job j, DemoState s) {
  final c = _clock(s, j);
  if (!_isIn(c)) return null;
  final inAt = DateTime.parse(c!['inAt'] as String);
  final t = j.today;
  final start = t != null ? _day(0, t.$1) : inAt;
  final end = t != null ? _day(0, t.$2) : inAt.add(const Duration(hours: 8));
  return {
    'id': c['shiftId'],
    'businessProfileId': j.bizId,
    'employeeId': 'emp-${j.id}',
    'shiftDate': _day(0, 0).toIso8601String(),
    'startTime': start.toIso8601String(),
    'endTime': end.toIso8601String(),
    'status': 'CLOCKED_IN',
    'shiftLabel': t?.$3 ?? 'Unscheduled shift',
    'breakMinutes': 30,
    'isLate': false,
    'clockedInAt': inAt.toIso8601String(),
  };
}

_Job _jobNamed(String? id, DemoCall call) {
  final all = _heldJobs();
  return all.firstWhere((j) => j.id == id, orElse: () => _jobFor(call));
}

/// The demo employer clocks a member in at the time it receives the request.
/// For a shift that began earlier today it stamps the start plus two minutes,
/// so the timer and the summary of a demo walk-through read like a real day
/// (the mock's 08:02). A real server stamps the moment it receives the call.
DateTime _stampIn(_Job j) {
  final now = DateTime.now();
  final t = j.today;
  if (t == null) return now;
  final stamp = _day(0, t.$1, 2);
  return now.isAfter(stamp) ? stamp : now;
}

List<Map<String, Object?>> _summaryRows(_Job j) {
  switch (j.vertical) {
    case 'Eat':
      return [
        {'label': 'Tables served', 'value': '14'},
        {'label': 'Orders taken', 'value': '31'},
        {'label': 'Sales taken', 'value': 'GH₵ 2,340.00'},
        {'label': 'Tips', 'value': null},
      ];
    case 'Shop':
      return [
        {'label': 'Sales rung', 'value': '23'},
        {'label': 'Items sold', 'value': '57'},
        {'label': 'Sales taken', 'value': 'GH₵ 1,184.50'},
        {'label': 'Cash in hand', 'value': null},
      ];
    case 'Stay':
      return [
        {'label': 'Guests checked in', 'value': '6'},
        {'label': 'Guests checked out', 'value': '5'},
        {'label': 'Requests handled', 'value': '9'},
      ];
    case 'Ride':
      return [
        {'label': 'Trips boarded', 'value': '3'},
        {'label': 'Seats sold', 'value': '41'},
        {'label': 'Counter sales', 'value': 'GH₵ 2,050.00'},
        {'label': 'Cash in hand', 'value': null},
      ];
    default:
      return [
        {'label': 'Pump sales', 'value': '38'},
        {'label': 'Litres sold', 'value': null},
        {'label': 'Tips', 'value': null},
      ];
  }
}

Map<String, dynamic> _openItems(_Job j, DemoState state) {
  final items = switch (j.vertical) {
    'Eat' => eatOpenItems(state),
    'Shop' => workShopOpenItems(state),
    'Stay' => workStayOpenItems(state),
    'Ride' => workRideOpenItems(state),
    'Fuel' => workFuelOpenItems(state),
    _ => ['Pump 3: closing meter reading not recorded'],
  };
  return {
    'success': true,
    'items': [
      for (final t in items) {'text': t},
    ],
    'handOver': [
      for (final (i, m) in j.team.indexed)
        {'id': 'h$i', 'name': m.$1, 'until': i == 0 ? '22:00' : '18:00'},
    ].take(2).toList(),
  };
}

Map<String, dynamic> _workToday(_Job j) {
  final metrics = switch (j.vertical) {
    'Eat' => [
      {'label': 'Tables', 'value': '5'},
      {'label': 'Orders', 'value': '14'},
      {'label': 'Tips', 'value': null},
    ],
    'Shop' => [
      {'label': 'Sales', 'value': '23'},
      {'label': 'Items', 'value': '57'},
      {'label': 'Cash', 'value': null},
    ],
    'Stay' => [
      {'label': 'Arrivals', 'value': '4'},
      {'label': 'In house', 'value': '17'},
      {'label': 'Requests', 'value': '3'},
    ],
    'Ride' => [
      {'label': 'Trips', 'value': '3'},
      {'label': 'Seats sold', 'value': '41'},
      {'label': 'Cash', 'value': null},
    ],
    _ => [
      {'label': 'Pumps', 'value': '4'},
      {'label': 'Sales', 'value': '38'},
      {'label': 'Litres', 'value': null},
    ],
  };
  final announced = j.vertical == 'Eat' || j.vertical == 'Shop';
  return {
    'success': true,
    'metrics': metrics,
    if (announced)
      'announcement': {
        'by': 'Efua A.',
        'role': 'Manager',
        'text': j.vertical == 'Eat'
            ? 'Special today: waakye plate GH₵ 45.00. Staff meal at 11:30.'
            : 'New stock is in the back room. Shelve it before noon.',
      },
    if (j.vertical == 'Eat')
      'target': {'label': 'Drinks upsell', 'done': 6, 'of': 10},
  };
}

// ── The handler ─────────────────────────────────────────────────────────────

StaffAccess demoStayAccess() {
  final job = _heldJobs().firstWhere((j) => j.id == 'stay');
  return StaffAccess(
    business: BusinessProfile.fromJson(_business(job)),
    permissions: job.rights.toSet(),
  );
}

DemoReply _inspection(DemoCall call, DemoState state, String? id) {
  if (!demoStayAccess().canInspectRooms) {
    return DemoReply.error(403, 'Inspection access required.');
  }
  final data = _housekeeping(state)['data'] as Map;
  final completed = (data['doneToday'] as List)
      .whereType<Map>()
      .where((t) => t['status'] == 'COMPLETED')
      .toList();
  if (id == null) {
    return DemoReply.ok({
      'success': true,
      'board': {'completed': completed},
    });
  }
  final task = completed.where((t) => t['id'] == id).firstOrNull;
  if (task == null || task['completedAt'] != call.body['expectedCompletedAt']) {
    return DemoReply.error(409, 'Review the latest clean.');
  }
  final passed = call.body['passed'];
  final reason = call.body['notes']?.toString().trim() ?? '';
  if (passed is! bool || (!passed && reason.isEmpty)) {
    return DemoReply.error(400, 'Check the inspection details.');
  }
  final b = state.bucket(_bucketName);
  final status = passed ? 'INSPECTED' : 'IN_PROGRESS';
  b['hk-$id'] = status;
  if (!passed) b['hk-reason-$id'] = reason;
  state.poke();
  return DemoReply.ok({
    'success': true,
    'task': {...task, 'status': status, 'inspectionPassed': passed},
  });
}

DemoReply? workHandler(DemoCall call) {
  final state = DemoState.instance;
  final path = call.path;
  // The catalog can open the supervisor's board outside the Work shell.
  if (path == '/business-os/hotel/housekeeping' && call.method == 'GET') {
    return _inspection(call, state, null);
  }
  final inspection = RegExp(
    r'^/business-os/hotel/housekeeping/([^/]+)/inspect$',
  ).firstMatch(path);
  if (inspection != null && call.method == 'POST') {
    return _inspection(call, state, inspection.group(1));
  }
  if (call.method == 'GET' && path == '/direct-messages/my-inbox') {
    return const DemoReply.ok({'success': true, 'conversations': []});
  }
  if (!state.workMode) {
    // No work is a confirmed result, including after a previously selected
    // job was switched off. A missing dashboard key means a failed check.
    if (!call.isRead) return null;
    switch (path) {
      case '/business-os/employees/me':
        return const DemoReply.ok({'success': true, 'employee': null});
      case '/business-os/employees/my-dashboard':
        return const DemoReply.ok({'success': true, 'dashboard': null});
      case '/business-os/employees/my-workplaces':
        return const DemoReply.ok({
          'success': true,
          'workplaces': [],
          'past': [],
        });
      case '/business-os/employees/team/inbox':
        return const DemoReply.ok({
          'success': true,
          'canChat': false,
          'conversations': [],
        });
      case '/business/me':
        return DemoReply.error(404, 'You have no business profile.');
    }
    return null;
  }

  final isWorkerPath =
      path.startsWith('/business-os/employees/') ||
      path == '/business-os/time-off/my-requests';

  final eat = eatHandler(call);
  if (eat != null) return eat;
  final shop = workShopHandler(call);
  if (shop != null) return shop;
  final stay = workStayHandler(call);
  if (stay != null) return stay;
  final ride = workRideHandler(call);
  if (ride != null) return ride;
  final fuel = workFuelHandler(call);
  if (fuel != null) return fuel;

  final job = _jobFor(call);
  final get = call.method == 'GET';

  final coverId = 'cover-${job.id}';
  final colleagueShift = _shift(
    job,
    'peer',
    3,
    10,
    18,
    'SCHEDULED',
    job.shiftLabels.first,
  );
  final offer = <String, dynamic>{
    'id': coverId,
    'status': 'PENDING',
    'canClaim': true,
    'isMine': false,
    'businessProfileId': job.bizId,
    'requestingShiftId': colleagueShift['id'],
    'requestingShift': {...colleagueShift, 'employeeId': 'peer-${job.id}'},
    'requestingEmployee': {
      'user': {'username': job.team.first.$1},
    },
  };
  if (get && path == '/business-os/employees/my-shift-swaps') {
    return DemoReply.ok({
      'success': true,
      'swaps': state.shiftCovers.values
          .where((s) => s['businessProfileId'] == job.bizId)
          .toList(),
    });
  }
  if (call.method == 'POST' &&
      path == '/business-os/shifts/swaps/$coverId/claim') {
    if (state.shiftCovers.containsKey(coverId) ||
        call.body['expectedStartTime'] != colleagueShift['startTime'] ||
        call.body['expectedEndTime'] != colleagueShift['endTime']) {
      return DemoReply.error(409, 'Refresh the shift before claiming.');
    }
    final swap = {
      ...offer,
      'canClaim': false,
      'claimingEmployeeId': 'emp-${job.id}',
    };
    state.shiftCovers[coverId] = swap;
    return DemoReply.ok({'success': true, 'swap': swap});
  }
  if (call.method == 'POST' &&
      path.startsWith('/business-os/employees/shifts/') &&
      path.endsWith('/request-swap')) {
    final id = path.split('/').reversed.elementAt(1);
    final shift = _shifts(
      job,
      state,
    ).where((row) => row['id'] == id).firstOrNull;
    if (shift == null ||
        shift['status'] != 'SCHEDULED' ||
        !DateTime.parse(shift['startTime']).isAfter(DateTime.now()) ||
        state.shiftCovers.containsKey(id)) {
      return DemoReply.error(
        409,
        'Refresh your shifts before requesting cover.',
      );
    }
    final swap = <String, dynamic>{
      'id': 'request-$id',
      'businessProfileId': job.bizId,
      'requestingShiftId': id,
      'requestingShift': shift,
      'status': 'PENDING',
      'isMine': true,
      'canClaim': false,
    };
    state.shiftCovers[id] = swap;
    return DemoReply.ok({'success': true, 'swap': swap});
  }
  const roster = '/business-os/employees/team';
  if (get && path == '$roster/inbox') {
    final jobs = _heldJobs().where((j) => _currentShift(j, state) != null);
    final conversations = <Map<String, dynamic>>[];
    for (final j in jobs) {
      final members = [...j.team, ('Esi Boateng', 'Staff', '')];
      for (final (i, (name, role, station)) in members.indexed) {
        final id = '${j.id}-$i';
        final last = state.teamThreads[id]?.lastOrNull;
        if (last != null) {
          conversations.add({
            'businessId': j.id,
            'businessName': j.name,
            'member': {
              'id': id,
              'name': name,
              'role': station.isEmpty ? role : station,
              'onDuty': i < j.team.length,
              'lastMessageAt': last['createdAt'],
            },
            'lastMessage': last,
          });
        }
      }
    }
    conversations.sort(
      (a, b) => (b['lastMessage']['createdAt'] as String).compareTo(
        a['lastMessage']['createdAt'],
      ),
    );
    return DemoReply.ok({
      'success': true,
      'canChat': jobs.isNotEmpty,
      'conversations': conversations,
    });
  }
  if (path == roster || path.startsWith('$roster/')) {
    if (call.query['workplace'] != job.id) {
      return DemoReply.error(403, 'Select a workplace.');
    }
    final members = [...job.team, ('Esi Boateng', 'Staff', '')];
    if (get && path == roster) {
      return DemoReply.ok({
        'success': true,
        'canChat': _currentShift(job, state) != null,
        'members': [
          for (final (i, (name, role, station)) in members.indexed)
            {
              'id': '${job.id}-$i',
              'name': name,
              'role': station.isEmpty ? role : station,
              'onDuty': i < job.team.length,
              'lastMessageAt':
                  state.teamThreads['${job.id}-$i']?.lastOrNull?['createdAt'],
            },
        ],
      });
    }
    final id = path.split('/').reversed.elementAt(1);
    if (!members.indexed.any((p) => id == '${job.id}-${p.$1}') ||
        path != '$roster/$id/messages') {
      return DemoReply.error(404, 'No team member.');
    }
    if (_currentShift(job, state) == null) {
      return DemoReply.error(403, 'Clock in to chat.');
    }
    final rows = state.teamThreads.putIfAbsent(id, () => []);
    if (get) return DemoReply.ok({'success': true, 'messages': rows});
    final key = call.body['requestId'];
    final text = call.body['text']?.toString().trim() ?? '';
    if (call.method != 'POST' ||
        key is! String ||
        text.isEmpty ||
        text.length > 1000) {
      return DemoReply.error(400, 'Check the message.');
    }
    if (!rows.any((r) => r['id'] == key)) {
      rows.add({
        'id': key,
        'mine': true,
        'text': text,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
    }
    return DemoReply.ok({
      'success': true,
      'message': rows.firstWhere((r) => r['id'] == key),
    });
  }
  if (get && path == '/business-os/employees/my-workplaces') {
    return DemoReply.ok({
      'success': true,
      'workplaces': [
        for (final j in _heldJobs())
          {
            'id': j.id,
            'businessName': j.name,
            'vertical': j.vertical,
            'roleLabel': j.title,
            'highestRole': j.highest,
            'todayShift': _todayShift(j, state),
            'hasPresenceDevice': j.device,
            'themeHex': j.theme,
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
        return DemoReply.ok({
          'success': true,
          'dashboard': _dashboard(job, state),
        });
      case '/business-os/employees/my-shifts':
        return DemoReply.ok({'success': true, 'shifts': _shifts(job, state)});
      case '/business-os/employees/my-payroll':
        return DemoReply.ok({'success': true, 'records': _payroll(job)});
      case '/business-os/employees/my-earnings':
        return DemoReply.ok({
          'currency': 'GHS',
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
        return DemoReply.ok({
          'success': true,
          'swaps': [if (!state.shiftCovers.containsKey(coverId)) offer],
        });
      case '/business-os/employees/work/open-items':
        return DemoReply.ok(_openItems(job, state));
      case '/business-os/employees/work/today':
        return DemoReply.ok(_workToday(job));
      // Stay
      case '/business-os/hotel/front-desk':
        return DemoReply.ok({'success': true, ..._frontDesk(state)});
      case '/business-os/reservations/waiting':
        return DemoReply.ok({'success': true, 'waiting': _stayAsks(state)});
      case '/business-os/hotel/rooms':
        return DemoReply.ok({
          'success': true,
          'rooms': [
            _room('r-204', '204', 2, _arrivalRoomStatus(state, 's11')),
            _room('r-305', '305', 3, _arrivalRoomStatus(state, 's12')),
            _room('r-310', '310', 3, 'AVAILABLE'),
          ],
        });
      case '/business-os/hotel/housekeeping/mine':
        return DemoReply.ok({'success': true, ..._housekeeping(state)});
      // Eat
      case '/dine-in/floor/menu':
        return DemoReply.ok({'success': true, ..._floorMenu()});
      // Ride
      case '/business-os/transit/manifests':
        return DemoReply.ok({'success': true, ..._manifests(state)});
    }
  }

  final b = state.bucket(_bucketName);

  // Clock in and out. A scheduled shift has its own path; with no shift the
  // PROPOSED unscheduled paths are used. Both answer with the server's time.
  final clockPath = RegExp(
    r'^/business-os/employees/(?:shifts/([^/]+)/)?clock-(in|out)$',
  ).firstMatch(path);
  if (call.method == 'POST' && clockPath != null) {
    final shiftId = clockPath.group(1);
    final j = _jobNamed(
      shiftId?.split('-').first ?? call.body['workplace']?.toString(),
      call,
    );
    final key = 'clock-${j.id}';
    final existing = _clock(state, j);
    if (clockPath.group(2) == 'in') {
      if (!_isIn(existing)) {
        final used = existing != null;
        final id = (j.today != null && !used && shiftId != null)
            ? shiftId
            : '${j.id}-open-${DateTime.now().millisecondsSinceEpoch}';
        b[key] = {'shiftId': id, 'inAt': _stampIn(j).toIso8601String()};
        state.poke();
      }
      final cur = _currentShift(j, state)!;
      return DemoReply.ok({
        'success': true,
        'serverTime': cur['clockedInAt'],
        'shift': cur,
      });
    }
    if (!_isIn(existing)) {
      return DemoReply.error(
        409,
        'You are not clocked in.',
        code: 'NOT_CLOCKED_IN',
      );
    }
    final out = DateTime.now();
    final cur = _currentShift(j, state)!;
    b[key] = {...existing!, 'outAt': out.toIso8601String()};
    state.poke();
    return DemoReply.ok({
      'success': true,
      'serverTime': out.toIso8601String(),
      'shift': {
        ...cur,
        'status': 'CLOCKED_OUT',
        'clockedOutAt': out.toIso8601String(),
      },
      'summary': {'rows': _summaryRows(j)},
    });
  }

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
    return DemoReply.created({'success': true, 'request': b[id]});
  }
  if (call.method == 'POST' &&
      path == '/business-os/employees/my-ewa-request') {
    return const DemoReply.ok({'success': true});
  }

  // Stay: answer a request.
  final answer = RegExp(
    r'^/reservations/(res-demo-ask-\d)/(confirm|decline)$',
  ).firstMatch(path);
  if (call.method == 'PATCH' && answer != null) {
    b['answered-${answer.group(1)}'] = answer.group(2);
    state.poke();
    return const DemoReply.ok({'success': true});
  }
  final dates = RegExp(
    r'^/business-os/reservations/(res-demo-ask-\d)'
    r'/(propose|respond)-reschedule$',
  ).firstMatch(path);
  if (call.method == 'POST' && dates != null) {
    if (dates.group(2) == 'respond') {
      b.remove('offer-${dates.group(1)}');
    } else {
      final said = call.body;
      b['offer-${dates.group(1)}'] = {
        'startDatetime': said['proposedStartDatetime'],
        'endDatetime': said['proposedEndDatetime'],
        'message': said['message'],
      };
    }
    state.poke();
    return const DemoReply.ok({'success': true});
  }

  // Stay: check in and out, take and finish a room.
  final checkIn = RegExp(r'^/reservations/([^/]+)/checkin-by-id$');
  if (call.method == 'POST' && checkIn.hasMatch(path)) {
    final id = checkIn.firstMatch(path)!.group(1)!;
    if (_arrivalRoomStatus(state, id) != 'AVAILABLE') {
      return DemoReply.error(
        409,
        'The room is not ready.',
        code: 'ROOM_NOT_READY',
      );
    }
    b['stay-$id'] = 'CHECKED_IN';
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
    if (done) {
      b['hk-time-${hk.group(1)}'] = DateTime.now().toUtc().toIso8601String();
      b.remove('hk-reason-${hk.group(1)}');
    }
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
