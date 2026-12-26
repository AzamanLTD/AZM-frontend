// lib/models/shared_bill_models.dart
// =============================================================================
// Shared bills and "pay for me" — the shapes /api/shared-bills returns.
//
// Money arrives as exact cedi strings ("12.35") and stays a string here: the
// app shows it, it never adds it up. Every total, paid and remaining figure
// comes from the server.
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/models/kitchen_state.dart';

String _s(Object? v) => v?.toString() ?? '';
String? _sn(Object? v) {
  final s = v?.toString();
  return s == null || s.isEmpty ? null : s;
}

Map<String, dynamic>? _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;

List<Map<String, dynamic>> _list(Object? v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

DateTime? _date(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// Like [ghs], but an amount the server did not send reads "—", never 0.00.
String ghsOrDash(String? amount) =>
    (amount == null || amount.trim().isEmpty) ? '—' : ghs(amount);

/// "GH₵ 1,234.50" from an exact cedi string.
String ghs(String? amount) {
  final raw = (amount == null || amount.isEmpty) ? '0.00' : amount;
  final negative = raw.startsWith('-');
  final body = negative ? raw.substring(1) : raw;
  final parts = body.split('.');
  final whole = parts.first;
  final cents = parts.length > 1
      ? parts[1].padRight(2, '0').substring(0, 2)
      : '00';
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(',');
    grouped.write(whole[i]);
  }
  return '${negative ? '-' : ''}GH₵ $grouped.$cents';
}

/// Pesewas from an exact cedi string, for comparing and checking sums.
int pesewas(String? amount) {
  final raw = (amount ?? '').trim();
  final m = RegExp(r'^(-?)(\d+)(?:\.(\d{1,2}))?$').firstMatch(raw);
  if (m == null) return 0;
  final whole = int.parse(m.group(2)!);
  final cents = int.parse((m.group(3) ?? '0').padRight(2, '0'));
  final v = whole * 100 + cents;
  return m.group(1) == '-' ? -v : v;
}

String cedisFromPesewas(int p) {
  final negative = p < 0;
  final a = p.abs();
  return '${negative ? '-' : ''}${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
}

class BillPerson {
  final String id;
  final String name;
  final String? avatarUrl;
  final String? role; // HOST | GUEST (people at the table only)
  final bool paid; // their part of the bill is paid (people at the table only)

  const BillPerson({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.role,
    this.paid = false,
  });

  bool get isHost => role == 'HOST';

  String get firstName {
    final n = name.trim();
    if (n.isEmpty) return 'Someone';
    final first = n.split(RegExp(r'[\s._]')).first;
    if (first.isEmpty) return n;
    return first[0].toUpperCase() + first.substring(1);
  }

  static BillPerson? maybe(Object? raw) {
    final m = _map(raw);
    if (m == null || m['id'] == null) return null;
    return BillPerson(
      id: _s(m['id']),
      name: _sn(PersonName.of(m)) ?? 'Someone',
      avatarUrl: _sn(m['profilePictureUrl']),
      role: _sn(m['role']),
      paid: m['paid'] == true,
    );
  }
}

/// One person's part of a line that has been paid: whose part it is, who paid
/// it (a friend may have), the cedi amount and when. Every field is the
/// server's `paidBy` entry on the line; an unknown one stays null.
class BillLinePart {
  /// Whose part it is.
  final BillPerson? person;

  /// Who paid it; null when the server did not name them.
  final BillPerson? payer;

  /// Someone other than the owner of the part paid it.
  final bool paidByFriend;
  final String? amountGhs;
  final DateTime? paidAt;

  const BillLinePart({
    this.person,
    this.payer,
    this.paidByFriend = false,
    this.amountGhs,
    this.paidAt,
  });

  factory BillLinePart.fromJson(Map<String, dynamic> j) => BillLinePart(
    person: BillPerson.maybe(j['person']),
    payer: BillPerson.maybe(j['payer']),
    paidByFriend: j['paidByFriend'] == true,
    amountGhs: _sn(j['amountGhs']),
    paidAt: _date(j['paidAt']),
  );
}

class BillLine {
  final String id;
  final String name;
  final int quantity;
  final String? lineTotalGhs;
  final BillPerson? orderedBy;
  final bool addedByStaff;

  /// Who pays for this line when the bill is split by what each ordered.
  final List<BillPerson> paidForBy;

  /// Nobody had it on their own: the whole table shares it.
  final bool sharedByTable;

  /// Money was paid on it, so who had it can no longer change.
  final bool locked;

  /// The viewer is one of the people paying for it.
  final bool mine;
  final bool canClaim;
  final bool canUnclaim;
  final bool canShare;

  /// Where the kitchen is with this line, as the shared-bill read says. Null
  /// when the server sent none (an older server): the screen then falls back
  /// to the tab read's per-line state.
  final KitchenState? kitchenState;

  /// Since when the line has been in [kitchenState]; null when not stored
  /// (or an older server). Never guessed.
  final DateTime? kitchenStateSince;

  /// Who has paid their part of this line (empty when none yet, or an older
  /// server). Shown only from here.
  final List<BillLinePart> paidBy;

  const BillLine({
    required this.id,
    required this.name,
    required this.quantity,
    this.lineTotalGhs,
    this.orderedBy,
    this.addedByStaff = false,
    this.paidForBy = const [],
    this.sharedByTable = false,
    this.locked = false,
    this.mine = false,
    this.canClaim = false,
    this.canUnclaim = false,
    this.canShare = false,
    this.kitchenState,
    this.kitchenStateSince,
    this.paidBy = const [],
  });

  bool get canChange => canClaim || canUnclaim || canShare;

  factory BillLine.fromJson(Map<String, dynamic> j) => BillLine(
    id: _s(j['id']),
    name: _sn(j['name']) ?? 'Item',
    quantity: (j['quantity'] as num?)?.toInt() ?? 1,
    lineTotalGhs: _sn(j['lineTotalGhs']),
    orderedBy: BillPerson.maybe(j['orderedBy']),
    addedByStaff: j['addedByStaff'] == true,
    paidForBy: _list(
      j['paidForBy'],
    ).map(BillPerson.maybe).whereType<BillPerson>().toList(),
    sharedByTable: j['sharedByTable'] == true,
    locked: j['locked'] == true,
    mine: j['mine'] == true,
    canClaim: j['canClaim'] == true,
    canUnclaim: j['canUnclaim'] == true,
    canShare: j['canShare'] == true,
    kitchenState: KitchenState.parse(j['kitchenState']),
    kitchenStateSince: _date(j['kitchenStateSince']),
    paidBy: _list(j['paidBy']).map(BillLinePart.fromJson).toList(),
  );
}

class BillShareLine {
  final String name;
  final String amountGhs;
  final int? sharedWith;
  const BillShareLine({
    required this.name,
    required this.amountGhs,
    this.sharedWith,
  });
}

class BillShare {
  final String id;
  final BillPerson person;
  final String amountGhs;
  final String status; // UNPAID | PAID
  final BillPerson? paidBy;
  final bool paidByFriend;
  final DateTime? paidAt;
  final String? paymentId;
  final String? receiptRef;
  final String? pendingRequestId;
  final BillPerson? pendingPayer;
  final List<BillShareLine> breakdown;

  const BillShare({
    required this.id,
    required this.person,
    required this.amountGhs,
    required this.status,
    this.paidBy,
    this.paidByFriend = false,
    this.paidAt,
    this.paymentId,
    this.receiptRef,
    this.pendingRequestId,
    this.pendingPayer,
    this.breakdown = const [],
  });

  bool get isPaid => status == 'PAID';

  factory BillShare.fromJson(Map<String, dynamic> j) {
    final pending = _map(j['pendingRequest']);
    return BillShare(
      id: _s(j['id']),
      person:
          BillPerson.maybe(j['person']) ??
          const BillPerson(id: '', name: 'Someone'),
      amountGhs: _sn(j['amountGhs']) ?? '0.00',
      status: _sn(j['status']) ?? 'UNPAID',
      paidBy: BillPerson.maybe(j['paidBy']),
      paidByFriend: j['paidByFriend'] == true,
      paidAt: _date(j['paidAt']),
      paymentId: _sn(j['paymentId']),
      receiptRef: _sn(j['receiptRef']),
      pendingRequestId: pending == null ? null : _sn(pending['id']),
      pendingPayer: pending == null ? null : BillPerson.maybe(pending['payer']),
      breakdown: _list(j['breakdown'])
          .map(
            (b) => BillShareLine(
              name: _sn(b['name']) ?? '',
              amountGhs: _sn(b['amountGhs']) ?? '0.00',
              sharedWith: (b['sharedWith'] as num?)?.toInt(),
            ),
          )
          .toList(),
    );
  }
}

class SharedBill {
  final String id;
  final String splitMode; // BY_ITEM (default) | EVEN | CUSTOM
  final String status; // OPEN | PAID
  final BillPerson? owner;
  final String totalGhs;
  final String paidGhs;
  final String remainingGhs;
  final bool locked;
  final List<BillShare> shares;

  const SharedBill({
    required this.id,
    required this.splitMode,
    required this.status,
    this.owner,
    required this.totalGhs,
    required this.paidGhs,
    required this.remainingGhs,
    required this.locked,
    required this.shares,
  });

  bool get isPaid => status == 'PAID';

  /// 0..1, from pesewas so it never drifts.
  double get progress {
    final t = pesewas(totalGhs);
    if (t <= 0) return 0;
    return (pesewas(paidGhs) / t).clamp(0.0, 1.0);
  }

  BillShare? shareOf(String userId) {
    for (final s in shares) {
      if (s.person.id == userId) return s;
    }
    return null;
  }

  factory SharedBill.fromJson(Map<String, dynamic> j) => SharedBill(
    id: _s(j['id']),
    splitMode: switch (_sn(j['splitMode'])) {
      'EVEN' => 'EVEN',
      'CUSTOM' => 'CUSTOM',
      _ => 'BY_ITEM',
    },
    status: _sn(j['status']) ?? 'OPEN',
    owner: BillPerson.maybe(j['owner']),
    totalGhs: _sn(j['totalGhs']) ?? '0.00',
    paidGhs: _sn(j['paidGhs']) ?? '0.00',
    remainingGhs: _sn(j['remainingGhs']) ?? '0.00',
    locked: j['locked'] == true,
    shares: _list(j['shares']).map(BillShare.fromJson).toList(),
  );
}

class BillPreviewPart {
  final String userId;
  final String amountGhs;
  const BillPreviewPart(this.userId, this.amountGhs);
}

class BillPayment {
  final String id;
  final String? receiptRef;
  final String amountGhs;
  final BillPerson? paidBy;
  final BillPerson? paidFor;
  final bool onBehalf;
  final DateTime? createdAt;

  const BillPayment({
    required this.id,
    this.receiptRef,
    required this.amountGhs,
    this.paidBy,
    this.paidFor,
    this.onBehalf = false,
    this.createdAt,
  });

  factory BillPayment.fromJson(Map<String, dynamic> j) => BillPayment(
    id: _s(j['id']),
    receiptRef: _sn(j['receiptRef']),
    amountGhs: _sn(j['amountGhs']) ?? '0.00',
    paidBy: BillPerson.maybe(j['paidBy']),
    paidFor: BillPerson.maybe(j['paidFor']),
    onBehalf: j['onBehalf'] == true,
    createdAt: _date(j['createdAt']),
  );
}

/// GET /api/shared-bills/dine-in/:tabId — a restaurant table's bill.
class TableBill {
  final String tabId;
  final String status; // the tab's: OPEN | FINALIZED | CLOSED ...
  final String? businessName;
  final String? businessLogoUrl;
  final String? tableLabel;
  final String? viewerId;
  final String? viewerRole; // HOST | GUEST
  final List<BillPerson> people;
  final List<BillLine> items;
  final String? subtotalGhs;
  final String? taxTotalGhs;
  final String? totalGhs;
  final SharedBill? bill;
  final List<BillPreviewPart> previewByItem;
  final List<BillPreviewPart> previewEven;
  final List<BillPayment> payments;

  /// BY_ITEM (default: each pays what they ordered) | EVEN | CUSTOM.
  final String splitMode;

  /// Someone has paid, so the split can no longer change.
  final bool splitLocked;

  /// People at the table can say who had a line.
  final bool linesOpen;

  /// The host may change the whole split (until anyone pays).
  final bool canChangeSplit;

  /// Anyone at the table may pay everything still owed.
  final bool canPayRest;

  const TableBill({
    required this.tabId,
    required this.status,
    this.businessName,
    this.businessLogoUrl,
    this.tableLabel,
    this.viewerId,
    this.viewerRole,
    this.people = const [],
    this.items = const [],
    this.subtotalGhs,
    this.taxTotalGhs,
    this.totalGhs,
    this.bill,
    this.previewByItem = const [],
    this.previewEven = const [],
    this.payments = const [],
    this.splitMode = 'BY_ITEM',
    this.splitLocked = false,
    this.linesOpen = false,
    this.canChangeSplit = false,
    this.canPayRest = false,
  });

  bool get isHost => viewerRole == 'HOST';

  /// What is still owed on the whole bill.
  String? get restGhs => bill?.remainingGhs;
  bool get billReady => status == 'FINALIZED';
  bool get isShared => people.length > 1 || (bill?.shares.length ?? 0) > 1;

  BillPerson? personById(String id) {
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }

  BillShare? get myShare => viewerId == null ? null : bill?.shareOf(viewerId!);

  /// Lines grouped by who ordered them; a waiter's lines under "The table".
  List<(BillPerson?, List<BillLine>)> get linesByPerson {
    final groups = <String, (BillPerson?, List<BillLine>)>{};
    for (final p in people) {
      groups[p.id] = (p, <BillLine>[]);
    }
    for (final line in items) {
      final key = line.orderedBy?.id ?? '';
      groups.putIfAbsent(key, () => (line.orderedBy, <BillLine>[]));
      groups[key]!.$2.add(line);
    }
    return groups.values.where((g) => g.$2.isNotEmpty).toList();
  }

  static List<BillPreviewPart> _parts(Object? raw) => _list(raw)
      .map(
        (p) => BillPreviewPart(_s(p['userId']), _sn(p['amountGhs']) ?? '0.00'),
      )
      .toList();

  factory TableBill.fromJson(Map<String, dynamic> j) {
    final business = _map(j['business']);
    final table = _map(j['table']);
    final viewer = _map(j['viewer']);
    final totals = _map(j['totals']);
    final preview = _map(j['preview']);
    final bill = _map(j['bill']);
    final split = _map(j['split']);
    return TableBill(
      tabId: _s(j['tabId']),
      status: _sn(j['status']) ?? 'OPEN',
      businessName: business == null ? null : _sn(business['businessName']),
      businessLogoUrl: business == null ? null : _sn(business['logoUrl']),
      tableLabel: table == null ? null : _sn(table['label']),
      viewerId: viewer == null ? null : _sn(viewer['id']),
      viewerRole: viewer == null ? null : _sn(viewer['role']),
      people: _list(
        j['people'],
      ).map(BillPerson.maybe).whereType<BillPerson>().toList(),
      items: _list(j['items']).map(BillLine.fromJson).toList(),
      subtotalGhs: totals == null ? null : _sn(totals['subtotalGhs']),
      taxTotalGhs: totals == null ? null : _sn(totals['taxTotalGhs']),
      totalGhs: totals == null ? null : _sn(totals['totalGhs']),
      bill: bill == null ? null : SharedBill.fromJson(bill),
      previewByItem: preview == null ? const [] : _parts(preview['byItem']),
      previewEven: preview == null ? const [] : _parts(preview['even']),
      payments: _list(j['payments']).map(BillPayment.fromJson).toList(),
      splitMode: switch (split == null ? null : _sn(split['mode'])) {
        'EVEN' => 'EVEN',
        'CUSTOM' => 'CUSTOM',
        _ => 'BY_ITEM',
      },
      splitLocked: split?['locked'] == true,
      linesOpen: split?['linesOpen'] == true,
      canChangeSplit: viewer?['canChangeSplit'] == true,
      canPayRest: viewer?['canPayRest'] == true,
    );
  }
}

/// A receipt: the payer's, the person paid for's, and the bill owner's.
class BillReceipt {
  final String paymentId;
  final String receiptRef;
  final String amountGhs;
  final DateTime? paidAt;
  final BillPerson? paidBy;
  final BillPerson? paidFor;
  final bool onBehalf;
  final String? businessName;
  final String? tableLabel;
  final String billTotalGhs;
  final String billPaidGhs;
  final String billRemainingGhs;
  final String billStatus;
  final List<BillShareLine> breakdown;

  const BillReceipt({
    required this.paymentId,
    required this.receiptRef,
    required this.amountGhs,
    this.paidAt,
    this.paidBy,
    this.paidFor,
    this.onBehalf = false,
    this.businessName,
    this.tableLabel,
    required this.billTotalGhs,
    required this.billPaidGhs,
    required this.billRemainingGhs,
    required this.billStatus,
    this.breakdown = const [],
  });

  factory BillReceipt.fromJson(Map<String, dynamic> j) {
    final business = _map(j['business']);
    final subject = _map(j['subject']);
    final bill = _map(j['bill']) ?? const {};
    return BillReceipt(
      paymentId: _s(j['paymentId']),
      receiptRef: _s(j['receiptRef']),
      amountGhs: _sn(j['amountGhs']) ?? '0.00',
      paidAt: _date(j['paidAt']),
      paidBy: BillPerson.maybe(j['paidBy']),
      paidFor: BillPerson.maybe(j['paidFor']),
      onBehalf: j['onBehalf'] == true,
      businessName: business == null ? null : _sn(business['businessName']),
      tableLabel: subject == null ? null : _sn(subject['tableLabel']),
      billTotalGhs: _sn(bill['totalGhs']) ?? '0.00',
      billPaidGhs: _sn(bill['paidGhs']) ?? '0.00',
      billRemainingGhs: _sn(bill['remainingGhs']) ?? '0.00',
      billStatus: _sn(bill['status']) ?? 'OPEN',
      breakdown: _list(j['breakdown'])
          .map(
            (b) => BillShareLine(
              name: _sn(b['name']) ?? '',
              amountGhs: _sn(b['amountGhs']) ?? '0.00',
              sharedWith: (b['sharedWith'] as num?)?.toInt(),
            ),
          )
          .toList(),
    );
  }
}

/// A "pay for me" card's live state (GET /api/shared-bills/requests/:id),
/// or the snapshot the chat message carries until that loads.
class BillPayRequest {
  final String id;
  final String status; // PENDING | PAID | DECLINED | CANCELLED | EXPIRED
  final String amountGhs;
  final String? businessName;
  final String? tableLabel;
  final String? requesterId;
  final String? requesterName;
  final String? payerId;
  final bool wholeBill;
  final bool canPay;
  final String? paymentId;
  final BillPerson? paidBy;

  const BillPayRequest({
    required this.id,
    required this.status,
    required this.amountGhs,
    this.businessName,
    this.tableLabel,
    this.requesterId,
    this.requesterName,
    this.payerId,
    this.wholeBill = false,
    this.canPay = false,
    this.paymentId,
    this.paidBy,
  });

  static String _amount(Object? raw) {
    final text = raw?.toString().trim() ?? '';
    return RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(text) ? text : '';
  }

  bool get isPending => status == 'PENDING';

  /// From the chat message's metadata (written when the card was sent).
  static BillPayRequest? fromMessageMetadata(Map<String, dynamic>? m) {
    if (m == null || m['payRequestId'] == null) return null;
    return BillPayRequest(
      id: _s(m['payRequestId']),
      status: _sn(m['status']) ?? 'PENDING',
      amountGhs: _amount(m['amountGhs']),
      businessName: _sn(m['businessName']),
      tableLabel: _sn(m['tableLabel']),
      requesterId: _sn(m['requesterId']),
      requesterName: _sn(m['requesterName']),
      wholeBill: m['wholeBill'] == true,
    );
  }

  factory BillPayRequest.fromJson(Map<String, dynamic> j) {
    final requester = BillPerson.maybe(j['requester']);
    final payer = BillPerson.maybe(j['payer']);
    final business = _map(j['business']);
    final payment = _map(j['payment']);
    return BillPayRequest(
      id: _s(j['id']),
      status: _sn(j['status']) ?? 'PENDING',
      amountGhs: _amount(j['amountGhs']),
      businessName: business == null ? null : _sn(business['businessName']),
      tableLabel: _sn(j['tableLabel']),
      requesterId: requester?.id,
      requesterName: requester?.name,
      payerId: payer?.id,
      wholeBill: j['wholeBill'] == true,
      canPay:
          j['canPay'] == true &&
          j['status'] == 'PENDING' &&
          _amount(j['amountGhs']).isNotEmpty,
      paymentId: payment == null ? null : _sn(payment['id']),
      paidBy: payment == null ? null : BillPerson.maybe(payment['paidBy']),
    );
  }

  /// "Pay Ama's bill at Auntie Muni's Kitchen — GH₵ 120.00"
  String headline({required bool forPayer}) {
    final who = requesterName ?? 'Someone';
    final where = businessName == null ? '' : ' at $businessName';
    final what = wholeBill ? 'bill' : 'share of the bill';
    final lead = forPayer ? 'Pay $who\'s $what$where' : 'Your $what$where';
    return '$lead — ${ghs(amountGhs)}';
  }
}
