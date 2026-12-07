// Shapes AZM-backend feat/shared-bills sends (services/sharedBillService.js
// buildDineInView, receiptFor, the BILL_PAY_REQUEST message metadata). Ama
// hosts table 4 at Auntie Muni's Kitchen with Kofi and Esi; Kofi paid Ama's
// part in her name; Esi's part was sent to Yaw in chat.

Map<String, dynamic> _p(int id, String name, {String? role}) => {
  'id': id,
  'username': name,
  'profilePictureUrl': null,
  'role': ?role,
};

Map<String, dynamic> tableBillJson({
  String status = 'FINALIZED',
  bool split = true,
  int viewerId = 7,
  String viewerRole = 'HOST',
}) => {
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
  'viewer': {'id': viewerId, 'role': viewerRole},
  'people': [
    {..._p(7, 'ama', role: 'HOST'), 'joinedAt': '2026-12-07T12:10:00Z'},
    {..._p(9, 'kofi', role: 'GUEST'), 'joinedAt': '2026-12-07T12:12:00Z'},
    {..._p(12, 'esi', role: 'GUEST'), 'joinedAt': '2026-12-07T12:15:00Z'},
  ],
  'leftOrRemoved': const [],
  'items': [
    _item('i1', 'Jollof with grilled chicken', 1, '85.00', 7),
    _item('i2', 'Banku & tilapia', 1, '110.00', 9),
    _item('i3', 'Kelewele', 1, '25.00', 12),
    _item('i4', 'Sobolo', 2, '30.00', null),
  ],
  'totals': {
    'subtotalGhs': '250.00',
    'taxTotalGhs': '20.25',
    'totalGhs': '270.25',
  },
  'totalsError': null,
  'bill': split
      ? {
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
          'paidGhs': '140.13',
          'remainingGhs': '130.12',
          'locked': true,
          'paidAt': null,
          'shares': [
            {
              'id': 's-ama',
              'person': _p(7, 'ama'),
              'amountGhs': '140.13',
              'status': 'PAID',
              'breakdown': null,
              'paidBy': _p(9, 'kofi'),
              'paidFor': _p(7, 'ama'),
              'paidByFriend': true,
              'paidAt': '2026-12-07T13:01:00Z',
              'paymentId': 'pay-1',
              'receiptRef': 'SB-7K2M9Q',
              'pendingRequest': null,
            },
            {
              'id': 's-esi',
              'person': _p(12, 'esi'),
              'amountGhs': '37.12',
              'status': 'UNPAID',
              'breakdown': null,
              'paidBy': null,
              'paidFor': null,
              'paidByFriend': false,
              'paidAt': null,
              'paymentId': null,
              'receiptRef': null,
              'pendingRequest': {
                'id': 'r-2',
                'payer': _p(21, 'yaw'),
                'createdAt': '2026-12-07T13:03:00Z',
              },
            },
            {
              'id': 's-kofi',
              'person': _p(9, 'kofi'),
              'amountGhs': '93.00',
              'status': 'UNPAID',
              'breakdown': null,
              'paidBy': null,
              'paidFor': null,
              'paidByFriend': false,
              'paidAt': null,
              'paymentId': null,
              'receiptRef': null,
              'pendingRequest': null,
            },
          ],
        }
      : null,
  'preview': split
      ? null
      : {
          'byItem': [
            {'userId': 7, 'amountGhs': '104.13'},
            {'userId': 9, 'amountGhs': '128.12'},
            {'userId': 12, 'amountGhs': '38.00'},
          ],
          'even': [
            {'userId': 7, 'amountGhs': '90.09'},
            {'userId': 9, 'amountGhs': '90.08'},
            {'userId': 12, 'amountGhs': '90.08'},
          ],
        },
  'payments': split
      ? [
          {
            'id': 'pay-1',
            'receiptRef': 'SB-7K2M9Q',
            'shareId': 's-ama',
            'amountGhs': '140.13',
            'paidBy': _p(9, 'kofi'),
            'paidFor': _p(7, 'ama'),
            'onBehalf': true,
            'payRequestId': 'r-1',
            'createdAt': '2026-12-07T13:01:00Z',
          },
        ]
      : const [],
};

Map<String, dynamic> _item(
  String id,
  String name,
  int qty,
  String total,
  int? by,
) => {
  'id': id,
  'name': name,
  'quantity': qty,
  'unitPriceGhs': null,
  'lineTotalGhs': total,
  'orderedBy': by == null
      ? null
      : _p(by, switch (by) {
          7 => 'ama',
          9 => 'kofi',
          _ => 'esi',
        }),
  'addedByStaff': by == null,
  'addedAt': '2026-12-07T12:20:00Z',
};

Map<String, dynamic> receiptJson() => {
  'paymentId': 'pay-1',
  'receiptRef': 'SB-7K2M9Q',
  'currency': 'GHS',
  'amountGhs': '140.13',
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
  'breakdown': [
    {'name': 'Jollof with grilled chicken', 'amountGhs': '85.00'},
    {'name': 'Sobolo', 'amountGhs': '10.00', 'sharedWith': 3},
    {'name': 'Tax', 'amountGhs': '45.13'},
  ],
  'bill': {
    'id': 'b-1',
    'totalGhs': '270.25',
    'paidGhs': '140.13',
    'remainingGhs': '130.12',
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
