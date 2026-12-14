// The exact JSON shapes the store-rewards server answers with (backend PR 491,
// controllers/storeRewardsController.js and the services behind it), kept in
// one place so the models, the HTTP mapping and the screens are all tested
// against the same thing.

Map<String, dynamic> orderRule({
  String ruleId = 'rule-orders',
  int current = 3,
  int target = 5,
  int remaining = 2,
  String reward = 'Free coffee',
}) => {
  'ruleId': ruleId,
  'kind': 'ORDER_COUNT',
  'repeatable': true,
  'reward': {'id': 'rw1', 'title': reward, 'type': 'FREE_ITEM', 'validDays': 5},
  'progress': {
    'unit': 'orders',
    'current': current,
    'target': target,
    'remaining': remaining,
    'streak': null,
  },
};

Map<String, dynamic> spendRule() => {
  'ruleId': 'rule-spend',
  'kind': 'SPEND_CEDI',
  'repeatable': false,
  'reward': {
    'id': 'rw2',
    'title': '10% off',
    'type': 'DISCOUNT_PERCENT',
    'validDays': 3,
  },
  'progress': {
    'unit': 'cedi',
    'current': '25.00',
    'target': '100.00',
    'remaining': '75.00',
    'streak': null,
  },
};

Map<String, dynamic> streakRule({int current = 3, int longest = 6}) => {
  'ruleId': 'rule-streak',
  'kind': 'ORDER_STREAK',
  'repeatable': true,
  'reward': {
    'id': 'rw3',
    'title': 'Date night',
    'type': 'BUNDLE',
    'validDays': 7,
  },
  'progress': {
    'unit': 'weeks',
    'current': current,
    'target': 4,
    'remaining': 4 - (current % 4),
    'streak': {'current': current, 'longest': longest},
  },
};

Map<String, dynamic> storeJson({
  String id = 'biz1',
  String? name = 'Kofi Kitchen',
  String state = 'ACTIVE',
  String? excluded,
  Object? orderCount = 7,
  Object? vouchersAvailable = 1,
  List<Map<String, dynamic>>? rules,
}) => {
  'businessProfileId': id,
  'businessName': name,
  'programState': state,
  'timezone': 'Africa/Accra',
  'termsText': null,
  'excluded': excluded,
  'orderCount': orderCount,
  'spendCedi': '310.00',
  'lastOrderAt': '2026-12-10T10:00:00.000Z',
  'rules': rules ?? [orderRule()],
  'vouchersAvailable': vouchersAvailable,
};

Map<String, dynamic> voucherJson({
  String id = 'g1',
  String status = 'AVAILABLE',
  String business = 'Kofi Kitchen',
  String type = 'DISCOUNT_PERCENT',
  String title = '20% off your next order',
  int? daysLeft = 3,
  String expiresAt = '2026-12-18T12:00:00.000Z',
}) => {
  'id': id,
  'status': status,
  'source': 'RULE',
  'businessProfileId': 'biz1',
  'businessName': business,
  'reward': {
    'id': 'rw1',
    'type': type,
    'title': title,
    'description': null,
    'percentOff': '20.00',
    'amountOffCedi': null,
    'minSpendCedi': '50.00',
    'itemName': null,
    'productId': null,
    'bundleItems': null,
    'bundlePriceCedi': null,
  },
  'grantedAt': '2026-12-15T12:00:00.000Z',
  'expiresAt': expiresAt,
  'redeemedAt': status == 'REDEEMED' ? '2026-12-16T09:00:00.000Z' : null,
  'revokedAt': null,
  'daysLeft': status == 'AVAILABLE' ? daysLeft : null,
  'codeActive': false,
};

Map<String, dynamic> drawJson({
  bool active = true,
  Object? myEntries = 4,
  Map<String, dynamic>? lastDraw,
}) => {
  'drawActive': active,
  'weekKey': '2026-W51',
  'closesAt': '2026-12-20T23:59:59.000Z',
  'myEntries': myEntries,
  'excluded': null,
  'lastDraw': lastDraw,
};
