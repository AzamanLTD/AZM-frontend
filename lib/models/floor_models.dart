// lib/models/floor_models.dart
// =============================================================================
// The waiter's floor (GET /api/dine-in/floor, AZM-backend
// services/dineInFloorService.js).
//
// Money is cedis, as the strings the server sends ("110.50"). A table whose
// total the server does not know (a legacy tab) has totalGhs null: the screen
// says so, it never shows 0.
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/models/kitchen_state.dart';

String? _str(Object? v) => v?.toString();
int _int(Object? v) => v is int ? v : int.tryParse('${v ?? ''}') ?? 0;
int? _intOrNull(Object? v) =>
    v == null ? null : (v is int ? v : int.tryParse('$v'));
DateTime? _date(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());
List<Map<String, dynamic>> _maps(Object? v) => v is List
    ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
    : const [];

class FloorWaiter {
  final int id;
  final String? username;
  final String? role;
  const FloorWaiter({required this.id, this.username, this.role});

  factory FloorWaiter.fromJson(Map<String, dynamic> j) => FloorWaiter(
    id: _int(j['id']),
    username: _str(j['username']),
    role: _str(j['role']),
  );

  String get name =>
      (username == null || username!.isEmpty) ? 'A waiter' : username!;
}

class FloorLine {
  final String tabItemId;
  final String name;
  final int quantity;

  /// Null for a state this app does not know (a newer backend).
  final KitchenState? kitchenState;
  final String? lineTotalGhs;

  /// What the kitchen was told about it: "no pepper".
  final String? note;

  /// Since when a waiter keeps it back for a later course.
  final DateTime? heldAt;
  final DateTime? estimatedReadyAt;
  const FloorLine({
    required this.tabItemId,
    required this.name,
    required this.quantity,
    this.kitchenState,
    this.lineTotalGhs,
    this.note,
    this.heldAt,
    this.estimatedReadyAt,
  });

  factory FloorLine.fromJson(Map<String, dynamic> j) => FloorLine(
    tabItemId: _str(j['tabItemId']) ?? '',
    name: _str(j['name']) ?? 'Dish',
    quantity: _int(j['quantity']),
    kitchenState: KitchenState.parse(_str(j['kitchenState'])),
    lineTotalGhs: _str(j['lineTotalGhs']),
    note: _str(j['note']),
    heldAt: _date(j['heldAt']),
    estimatedReadyAt: _date(j['estimatedReadyAt']),
  );

  bool get isCourseHeld => heldAt != null;

  /// Not with the kitchen's hands on it yet, so it can still be kept back.
  bool get canHold =>
      !isCourseHeld &&
      (kitchenState == KitchenState.awaitingConfirmation ||
          kitchenState == KitchenState.held ||
          kitchenState == KitchenState.sent);
}

class FloorTicketItem {
  final String id;
  final String name;
  final int quantity;
  final String status;
  final String? tabItemId;
  const FloorTicketItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.status,
    this.tabItemId,
  });

  factory FloorTicketItem.fromJson(Map<String, dynamic> j) => FloorTicketItem(
    id: _str(j['id']) ?? '',
    name: _str(j['name']) ?? 'Dish',
    quantity: _int(j['quantity']),
    status: _str(j['status']) ?? '',
    tabItemId: _str(j['dineInTabItemId']),
  );
}

class FloorTicket {
  final String id;
  final String status;
  final int? ticketNumber;
  final String? station;
  final List<FloorTicketItem> items;
  const FloorTicket({
    required this.id,
    required this.status,
    this.ticketNumber,
    this.station,
    this.items = const [],
  });

  bool get awaitingConfirmation => status == 'PENDING';

  factory FloorTicket.fromJson(Map<String, dynamic> j) => FloorTicket(
    id: _str(j['id']) ?? '',
    status: _str(j['status']) ?? '',
    ticketNumber: _intOrNull(j['ticketNumber']),
    station: _str(j['station']),
    items: _maps(j['items']).map(FloorTicketItem.fromJson).toList(),
  );
}

/// A dish waiting on the pass for this table.
class FloorReadyItem {
  final String orderId;
  final String itemId;
  final String? tabItemId;
  final String name;
  final int quantity;
  const FloorReadyItem({
    required this.orderId,
    required this.itemId,
    required this.name,
    required this.quantity,
    this.tabItemId,
  });

  factory FloorReadyItem.fromJson(Map<String, dynamic> j) => FloorReadyItem(
    orderId: _str(j['orderId']) ?? '',
    itemId: _str(j['itemId']) ?? '',
    tabItemId: _str(j['tabItemId']),
    name: _str(j['name']) ?? 'Dish',
    quantity: _int(j['quantity']),
  );

  Map<String, dynamic> toRef() => {'orderId': orderId, 'itemId': itemId};
}

class FloorTable {
  final String tabId;
  final String status;
  final String? locationId;
  final String? tableId;
  final String? tableLabel;
  final String? guestLabel;
  final bool walkIn;
  final String? customerName;
  final int guestCount;
  final DateTime? openedAt;
  final String? openedVia;
  final DateTime? billRequestedAt;
  final String? totalGhs;
  final FloorWaiter? waiter;
  final bool mine;
  final List<FloorLine> lines;
  final List<FloorTicket> tickets;
  final List<FloorReadyItem> readyItems;
  final int awaitingTickets;
  final int inKitchenTickets;

  /// What the guest is asked for, the restaurant's tax included. Only on the
  /// answer for one table, and null while the server cannot say.
  final String? dueGhs;
  final String? taxGhs;

  const FloorTable({
    required this.tabId,
    required this.status,
    this.locationId,
    this.tableId,
    this.tableLabel,
    this.guestLabel,
    this.walkIn = false,
    this.customerName,
    this.guestCount = 0,
    this.openedAt,
    this.openedVia,
    this.billRequestedAt,
    this.totalGhs,
    this.waiter,
    this.mine = false,
    this.lines = const [],
    this.tickets = const [],
    this.readyItems = const [],
    this.awaitingTickets = 0,
    this.inKitchenTickets = 0,
    this.dueGhs,
    this.taxGhs,
  });

  factory FloorTable.fromJson(Map<String, dynamic> j) {
    final table = j['table'] is Map
        ? Map<String, dynamic>.from(j['table'] as Map)
        : null;
    final customer = j['customer'] is Map
        ? Map<String, dynamic>.from(j['customer'] as Map)
        : null;
    final waiter = j['waiter'] is Map
        ? Map<String, dynamic>.from(j['waiter'] as Map)
        : null;
    final counts = j['counts'] is Map
        ? Map<String, dynamic>.from(j['counts'] as Map)
        : const <String, dynamic>{};
    final bill = j['bill'] is Map
        ? Map<String, dynamic>.from(j['bill'] as Map)
        : const <String, dynamic>{};
    return FloorTable(
      tabId: _str(j['tabId']) ?? '',
      status: _str(j['status']) ?? 'OPEN',
      locationId: _str(j['locationId']),
      tableId: _str(table?['id']),
      tableLabel: _str(table?['label']),
      guestLabel: _str(j['guestLabel']),
      walkIn: j['walkIn'] == true,
      customerName: _str(PersonName.of(customer)),
      guestCount: _int(j['guestCount']),
      openedAt: _date(j['openedAt']),
      openedVia: _str(j['openedVia']),
      billRequestedAt: _date(j['billRequestedAt']),
      totalGhs: _str(j['totalGhs']),
      waiter: waiter == null ? null : FloorWaiter.fromJson(waiter),
      mine: j['mine'] == true,
      lines: _maps(j['lines']).map(FloorLine.fromJson).toList(),
      tickets: _maps(j['tickets']).map(FloorTicket.fromJson).toList(),
      readyItems: _maps(j['readyItems']).map(FloorReadyItem.fromJson).toList(),
      awaitingTickets: _int(counts['awaitingConfirmation']),
      inKitchenTickets: _int(counts['inKitchen']),
      dueGhs: _str(bill['dueGhs']),
      taxGhs: _str(bill['taxGhs']),
    );
  }

  /// What the waiter calls the table: its label, else the guest's name.
  String get title {
    if (tableLabel != null && tableLabel!.isNotEmpty) return tableLabel!;
    if (guestLabel != null && guestLabel!.isNotEmpty) return guestLabel!;
    if (customerName != null && customerName!.isNotEmpty) return customerName!;
    return 'Table';
  }

  /// Short mark for the table tile ("T4", "12", "AM").
  String get badge {
    final t = title.trim();
    if (tableLabel != null && tableLabel!.isNotEmpty) {
      final compact = t.replaceAll(
        RegExp(r'^table\s*', caseSensitive: false),
        '',
      );
      return compact.length <= 4 ? compact : compact.substring(0, 4);
    }
    final parts = t.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length.clamp(1, 2))
          .toUpperCase();
    }
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  bool get billRequested => billRequestedAt != null;
  bool get isFinalized => status == 'FINALIZED';
  bool get nobodys => waiter == null;
  Iterable<FloorTicket> get newOrders =>
      tickets.where((t) => t.awaitingConfirmation);
  int get readyCount => readyItems.fold(0, (n, i) => n + i.quantity);
  int get awaitingDishCount => tickets
      .where((t) => t.awaitingConfirmation)
      .fold(0, (n, t) => n + t.items.fold(0, (m, i) => m + i.quantity));

  /// Whether something on this table is waiting for a waiter.
  bool get needsAttention =>
      readyItems.isNotEmpty || awaitingTickets > 0 || billRequested;
}

class FloorFreeTable {
  final String id;
  final String label;
  final String? locationId;
  final int? seats;

  /// Only a mark: guests can be seated here, and seating them clears it.
  final bool needsCleaning;
  const FloorFreeTable({
    required this.id,
    required this.label,
    this.locationId,
    this.seats,
    this.needsCleaning = false,
  });

  factory FloorFreeTable.fromJson(Map<String, dynamic> j) => FloorFreeTable(
    id: _str(j['id']) ?? '',
    label: _str(j['label']) ?? 'Table',
    locationId: _str(j['locationId']),
    seats: _intOrNull(j['seats']),
    needsCleaning: j['needsCleaning'] == true,
  );
}

/// One of the places a business has.
typedef FloorBranch = ({String id, String name});

class FloorSnapshot {
  final int? myUserId;
  final bool canAssign;
  final List<FloorTable> tables;
  final List<FloorFreeTable> freeTables;
  final List<FloorWaiter> waiters;
  final List<FloorBranch> branches;

  const FloorSnapshot({
    this.myUserId,
    this.canAssign = false,
    this.tables = const [],
    this.freeTables = const [],
    this.waiters = const [],
    this.branches = const [],
  });

  factory FloorSnapshot.fromJson(Map<String, dynamic> j) {
    final me = j['me'] is Map
        ? Map<String, dynamic>.from(j['me'] as Map)
        : const <String, dynamic>{};
    return FloorSnapshot(
      myUserId: _intOrNull(me['userId']),
      canAssign: j['canAssign'] == true,
      tables: _maps(j['tables']).map(FloorTable.fromJson).toList(),
      freeTables: _maps(j['freeTables']).map(FloorFreeTable.fromJson).toList(),
      waiters: _maps(j['waiters']).map(FloorWaiter.fromJson).toList(),
      branches: [
        for (final b in _maps(j['branches']))
          if (_str(b['id']) case final id?)
            (id: id, name: _str(b['label']) ?? 'Branch'),
      ],
    );
  }

  /// The same floor with these tables and free tables.
  FloorSnapshot withTables(
    List<FloorTable> tables,
    List<FloorFreeTable> freeTables,
  ) => FloorSnapshot(
    myUserId: myUserId,
    canAssign: canAssign,
    tables: tables,
    freeTables: freeTables,
    waiters: waiters,
    branches: branches,
  );

  List<FloorTable> get mine => tables.where((t) => t.mine).toList();
  List<FloorTable> get unassigned => tables.where((t) => t.nobodys).toList();
  List<FloorTable> get others =>
      tables.where((t) => !t.mine && !t.nobodys).toList();

  int get readyForMe => mine.fold(0, (n, t) => n + t.readyCount);
  int get toConfirmForMe => mine.fold(0, (n, t) => n + t.awaitingDishCount);

  FloorTable? byTab(String tabId) {
    for (final t in tables) {
      if (t.tabId == tabId) return t;
    }
    return null;
  }
}

class FloorDish {
  final String id;
  final String name;
  final String? sectionId;
  final String? priceGhs;
  final bool soldOut;
  final String? imageUrl;

  /// The dish as the server sent it, sizes and extras included, for the sheet
  /// a guest chooses in too.
  final Map<String, dynamic> raw;
  const FloorDish({
    required this.id,
    required this.name,
    this.sectionId,
    this.priceGhs,
    this.soldOut = false,
    this.imageUrl,
    this.raw = const {},
  });

  bool get hasChoices =>
      (raw['variants'] is List && (raw['variants'] as List).isNotEmpty) ||
      (raw['modifierGroups'] is List &&
          (raw['modifierGroups'] as List).isNotEmpty);

  /// A cedi tab takes only a dish with a cedi price that is not sold out.
  bool get orderable => !soldOut && priceGhs != null;

  factory FloorDish.fromJson(Map<String, dynamic> j) => FloorDish(
    id: _str(j['id']) ?? '',
    name: _str(j['name']) ?? 'Dish',
    sectionId: _str(j['sectionId']),
    priceGhs: _str(j['priceGhs']),
    soldOut: j['soldOut'] == true,
    imageUrl: _str(j['imageUrl']),
    raw: {
      ...j,
      if (_str(j['imageUrl']) case final picture?) 'imageUrls': [picture],
    },
  );
}

class FloorMenuSection {
  final String? id;
  final String name;
  final List<FloorDish> dishes;
  const FloorMenuSection({this.id, required this.name, this.dishes = const []});

  factory FloorMenuSection.fromJson(Map<String, dynamic> j) => FloorMenuSection(
    id: _str(j['id']),
    name: _str(j['name']) ?? 'Menu',
    dishes: _maps(j['dishes']).map(FloorDish.fromJson).toList(),
  );
}

class FloorMenu {
  final List<FloorMenuSection> sections;
  const FloorMenu(this.sections);

  factory FloorMenu.fromJson(Map<String, dynamic> j) =>
      FloorMenu(_maps(j['sections']).map(FloorMenuSection.fromJson).toList());
}

/// Cedi amounts as the waiter reads them: "GH₵ 110.50".
String floorCedi(String? amount) =>
    amount == null ? 'Amount unknown' : 'GH₵ $amount';
