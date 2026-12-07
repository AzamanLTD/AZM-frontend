// Shapes AZM-backend feat/shared-bills sends (services/sharedBillService.js
// buildDineInView, receiptFor, the BILL_PAY_REQUEST message metadata). Ama
// hosts table 4 at Auntie Muni's Kitchen with Kofi and Esi.
//
// The numbers follow the server's default split, by what each person
// ordered, exactly: Ama 85.00, Kofi 110.00, Esi 25.00, and the waiter's
// Sobolo (30.00) shared by the table, 10.00 each. Subtotal 250.00, tax 20.25
// shared in proportion to each person's lines (95 / 120 / 35):
//   Ama  95.00 + 7.70 = 102.70
//   Kofi 120.00 + 9.72 = 129.72
//   Esi  35.00 + 2.83 =  37.83   (102.70 + 129.72 + 37.83 = 270.25)
//
// Stages: 'open' (still eating, a preview), 'ready' (the bill came; nobody
// has paid) and 'paying' (Kofi paid Ama's part in her name; Esi sent hers to
// Yaw in chat; Kofi's own part is still to pay).

Map<String, dynamic> _p(int id, String name, {String? role, bool? paid}) => {
  'id': id,
  'username': name,
  'profilePictureUrl': null,
  'role': ?role,
  'paid': ?paid,
};

const _names = {7: 'ama', 9: 'kofi', 12: 'esi'};

List<Map<String, dynamic>> _shareLines(int who) => [
  if (who == 7) {'itemId': 'i1', 'name': 'Jollof with grilled chicken', 'quantity': 1, 'amountGhs': '85.00', 'sharedWith': 1},
  if (who == 9) {'itemId': 'i2', 'name': 'Banku & tilapia', 'quantity': 1, 'amountGhs': '110.00', 'sharedWith': 1},
  if (who == 12) {'itemId': 'i3', 'name': 'Kelewele', 'quantity': 1, 'amountGhs': '25.00', 'sharedWith': 1},
  {'itemId': 'i4', 'name': 'Sobolo', 'quantity': 2, 'amountGhs': '10.00', 'sharedWith': 3},
  {
    'itemId': null,
    'name': 'Tax',
    'quantity': 1,
    'amountGhs': switch (who) {
      7 => '7.70',
      9 => '9.72',
      _ => '2.83',
    },
    'sharedWith': null,
  },
];

Map<String, dynamic> _share(
  String id,
  int who,
  String amount, {
  bool paid = false,
  int? paidBy,
  Map<String, dynamic>? pending,
}) => {
  'id': id,
  'person': _p(who, _names[who]!),
  'amountGhs': amount,
  'status': paid ? 'PAID' : 'UNPAID',
  'breakdown': _shareLines(who),
  'paidBy': paidBy == null ? null : _p(paidBy, _names[paidBy] ?? 'yaw'),
  'paidFor': paid ? _p(who, _names[who]!) : null,
  'paidByFriend': paid && paidBy != null && paidBy != who,
  'paidAt': paid ? '2026-12-07T13:01:00Z' : null,
  'paymentId': paid ? 'pay-1' : null,
  'receiptRef': paid ? 'SB-7K2M9Q' : null,
  'pendingRequest': pending,
};

Map<String, dynamic> tableBillJson({
  String stage = 'paying',
  int viewerId = 7,
  String viewerRole = 'HOST',
}) {
  final open = stage == 'open';
  final paying = stage == 'paying';
  final status = open ? 'OPEN' : 'FINALIZED';
  // Once Ama's part is paid, the lines it covered (her Jollof, the shared
  // Sobolo) are fixed, and Ama, paid up, takes on no more lines.
  final locked = paying ? {'i1', 'i4'} : <String>{};
  final viewerPaid = paying && viewerId == 7;
  Map<String, dynamic> item(String id, String name, int qty, String total, int? by) {
    final shared = by == null;
    final owners = shared ? const [7, 9, 12] : [by];
    final mine = owners.contains(viewerId);
    final isLocked = locked.contains(id);
    return {
      'id': id,
      'name': name,
      'quantity': qty,
      'unitPriceGhs': null,
      'lineTotalGhs': total,
      'orderedBy': by == null ? null : _p(by, _names[by]!),
      'addedByStaff': by == null,
      'addedAt': '2026-12-07T12:20:00Z',
      'paidForBy': [for (final o in owners) _p(o, _names[o]!)],
      'sharedByTable': shared,
      'chosen': false,
      'locked': isLocked,
      'mine': mine,
      'canClaim': !isLocked && !viewerPaid && !(mine && !shared),
      'canUnclaim': !isLocked && mine && !shared,
      'canShare': !isLocked && !shared,
    };
  }

  return {
    'success': true,
    'tabId': 't-1',
    'status': status,
    'currency': 'GHS',
    'business': {
      'id': 'bp-1',
      'businessName': "Auntie Muni's Kitchen",
      'logoUrl': null,
    },
    'table': {'id': 'tb-4', 'label': 'Table 4'},
    'viewer': {
      'id': viewerId,
      'role': viewerRole,
      'canChangeSplit': viewerRole == 'HOST' && stage == 'ready',
      'canPayRest': !open,
      'myShare': null,
    },
    'split': {'mode': 'BY_ITEM', 'locked': paying, 'linesOpen': true},
    'people': [
      {..._p(7, 'ama', role: 'HOST', paid: paying), 'joinedAt': '2026-12-07T12:10:00Z'},
      {..._p(9, 'kofi', role: 'GUEST', paid: false), 'joinedAt': '2026-12-07T12:12:00Z'},
      {..._p(12, 'esi', role: 'GUEST', paid: false), 'joinedAt': '2026-12-07T12:15:00Z'},
    ],
    'leftOrRemoved': const [],
    'items': [
      item('i1', 'Jollof with grilled chicken', 1, '85.00', 7),
      item('i2', 'Banku & tilapia', 1, '110.00', 9),
      item('i3', 'Kelewele', 1, '25.00', 12),
      item('i4', 'Sobolo', 2, '30.00', null),
    ],
    'totals': {
      'subtotalGhs': '250.00',
      'taxTotalGhs': '20.25',
      'totalGhs': '270.25',
    },
    'totalsError': null,
    'bill': open
        ? null
        : {
            'id': 'b-1',
            'subjectType': 'DINE_IN_TAB',
            'subjectId': 't-1',
            'currency': 'GHS',
            'splitMode': 'BY_ITEM',
            'status': 'OPEN',
            'owner': _p(7, 'ama'),
            'subtotalGhs': '250.00',
            'taxTotalGhs': '20.25',
            'totalGhs': '270.25',
            'paidGhs': paying ? '102.70' : '0.00',
            'remainingGhs': paying ? '167.55' : '270.25',
            'locked': paying,
            'paidAt': null,
            'shares': [
              _share('s-ama', 7, '102.70', paid: paying, paidBy: paying ? 9 : null),
              _share('s-kofi', 9, '129.72'),
              _share(
                's-esi',
                12,
                '37.83',
                pending: paying
                    ? {
                        'id': 'r-2',
                        'payer': _p(21, 'yaw'),
                        'createdAt': '2026-12-07T13:03:00Z',
                      }
                    : null,
              ),
            ],
          },
    'preview': open
        ? {
            'byItem': [
              {'userId': 7, 'amountGhs': '102.70'},
              {'userId': 9, 'amountGhs': '129.72'},
              {'userId': 12, 'amountGhs': '37.83'},
            ],
            'even': [
              {'userId': 7, 'amountGhs': '90.09'},
              {'userId': 9, 'amountGhs': '90.08'},
              {'userId': 12, 'amountGhs': '90.08'},
            ],
          }
        : null,
    'payments': paying
        ? [
            {
              'id': 'pay-1',
              'receiptRef': 'SB-7K2M9Q',
              'shareId': 's-ama',
              'amountGhs': '102.70',
              'paidBy': _p(9, 'kofi'),
              'paidFor': _p(7, 'ama'),
              'onBehalf': true,
              'payRequestId': 'r-1',
              'createdAt': '2026-12-07T13:01:00Z',
            },
          ]
        : const [],
  };
}

Map<String, dynamic> receiptJson() => {
  'paymentId': 'pay-1',
  'receiptRef': 'SB-7K2M9Q',
  'currency': 'GHS',
  'amountGhs': '102.70',
  'paidAt': '2026-12-07T13:01:00Z',
  'paidBy': _p(9, 'kofi'),
  'paidFor': _p(7, 'ama'),
  'onBehalf': true,
  'billOwner': _p(7, 'ama'),
  'business': {
    'id': 'bp-1',
    'businessName': "Auntie Muni's Kitchen",
    'logoUrl': null,
  },
  'subject': {'type': 'DINE_IN_TAB', 'id': 't-1', 'tableLabel': 'Table 4'},
  'breakdown': _shareLines(7),
  'bill': {
    'id': 'b-1',
    'totalGhs': '270.25',
    'paidGhs': '102.70',
    'remainingGhs': '167.55',
    'status': 'OPEN',
  },
};

Map<String, dynamic> payRequestMetadata() => {
  'kind': 'SHARED_BILL_PAY_REQUEST',
  'payRequestId': 'r-1',
  'billId': 'b-1',
  'shareId': 's-ama',
  'subjectType': 'DINE_IN_TAB',
  'subjectId': 't-1',
  'amountGhs': '120.00',
  'currency': 'GHS',
  'businessName': "Auntie Muni's Kitchen",
  'businessLogoUrl': null,
  'tableLabel': 'Table 4',
  'requesterId': 7,
  'requesterName': 'Ama',
  'wholeBill': true,
  'status': 'PENDING',
};

Map<String, dynamic> payRequestMessageJson() => {
  'id': 'm-1',
  'friendshipId': 'f-1',
  'senderId': 7,
  'content': "Pay Ama's bill at Auntie Muni's Kitchen — GH₵ 120.00",
  'messageType': 'BILL_PAY_REQUEST',
  'metadata': payRequestMetadata(),
  'createdAt': '2026-12-07T13:00:00Z',
  'sender': {'id': 7, 'username': 'Ama'},
};
