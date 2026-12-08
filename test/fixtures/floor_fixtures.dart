// A waiter's floor in the shapes AZM-backend services/dineInFloorService.js
// sends: two tables of mine (one with dishes on the pass, one waiting for me
// to confirm), one nobody has taken, one another waiter has.

Map<String, dynamic> table({
  required String tabId,
  required String label,
  int? waiterId,
  String? waiterName,
  bool mine = false,
  List<Map<String, dynamic>> lines = const [],
  List<Map<String, dynamic>> tickets = const [],
  List<Map<String, dynamic>> ready = const [],
  String? total = '70.00',
  int awaiting = 0,
  int guests = 1,
}) => {
  'tabId': tabId,
  'status': 'OPEN',
  'locationId': 'loc-1',
  'table': {'id': 'tbl-$tabId', 'label': label},
  'guestLabel': null,
  'walkIn': false,
  'customer': {'id': 9, 'username': 'ama'},
  'guestCount': guests,
  'openedAt': '2026-12-08T12:35:00Z',
  'openedVia': null,
  'billRequestedAt': null,
  'currency': total == null ? null : 'GHS',
  'totalGhs': total,
  'waiter': waiterId == null ? null : {'id': waiterId, 'username': waiterName},
  'mine': mine,
  'lines': lines,
  'tickets': tickets,
  'readyItems': ready,
  'counts': {
    'awaitingConfirmation': awaiting,
    'ready': ready.length,
    'inKitchen': 0,
  },
};

Map<String, dynamic> line(
  String id,
  String name,
  int q,
  String state, [
  String? amount,
]) => {
  'tabItemId': id,
  'name': name,
  'quantity': q,
  'kitchenState': state,
  'lineTotalGhs': amount,
};

Map<String, dynamic> floorFixture() => {
  'me': {'userId': 31},
  'canAssign': false,
  'tables': [
    table(
      tabId: 'mine-ready',
      label: 'T4',
      waiterId: 31,
      waiterName: 'kojo',
      mine: true,
      guests: 6,
      total: '110.50',
      lines: [
        line('l1', 'Jollof', 2, 'READY', '70.00'),
        line('l2', 'Suya', 1, 'PREPARING', '40.50'),
      ],
      ready: [
        {
          'orderId': 'k1',
          'itemId': 'i1',
          'tabItemId': 'l1',
          'name': 'Jollof',
          'quantity': 2,
        },
      ],
    ),
    table(
      tabId: 'mine-wait',
      label: 'T7',
      waiterId: 31,
      waiterName: 'kojo',
      mine: true,
      awaiting: 1,
      lines: [line('l3', 'Banku', 3, 'AWAITING_CONFIRMATION', '60.00')],
      tickets: [
        {
          'id': 'k9',
          'status': 'PENDING',
          'ticketNumber': 12,
          'station': 'HOT',
          'items': [
            {
              'id': 'i9',
              'name': 'Banku',
              'quantity': 3,
              'status': 'PENDING',
              'dineInTabItemId': 'l3',
            },
          ],
        },
      ],
    ),
    table(tabId: 'free', label: 'T2'),
    table(
      tabId: 'theirs',
      label: 'T9',
      waiterId: 44,
      waiterName: 'efua',
      total: null,
    ),
  ],
  'freeTables': [
    {'id': 'tbl-5', 'label': 'T5', 'locationId': 'loc-1', 'seats': 4},
  ],
};
