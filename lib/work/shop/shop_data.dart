// lib/work/shop/shop_data.dart
// =============================================================================
// THE PHONE TILL, THE STOCK LIST AND THE COUNT (Work mode, Shop).
//
// Existing server routes used: GET /business-os/pos/products (what this branch
// can sell, with sizes, for the tiles), POST /business-os/pos/orders/:id/undo,
// GET /business-os/retail/products/lookup (a barcode or SKU),
// GET /business-os/retail/low-stock, GET /business-os/retail/stock-movements,
// PATCH /business-os/retail/products/:id/
// barcode (stockQty), and POST /business-os/pos/order (a cash sale).
//
// PROPOSED, not in the backend (the mocks' README lists them as missing): a
// staff-started Mobile Money prompt or Azaman-code sale
// (POST /business-os/pos/payment-intents and its status, cancel and resend) and
// a count sent to a manager (POST /business-os/retail/count-requests). Against
// a server without them the till says so in words and takes cash instead.
//
// Rules this file keeps: cedis only; an unknown price or stock is "—", never 0;
// a sale is "paid" only after the server says so; one idempotency key per
// logical sale, so a retry never double-charges.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/business_kit/business_api.dart'
    show readCedis, readInt, readList, readMap, readText, readTime;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/shop/stock_transfer_data.dart'
    show transferSerialError;
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart' show ShopBranch;

/// A null scope means the previous server contract. An explicit empty
/// list for a restricted cashier means no outlet is available.
typedef TillScope = ({List<ShopBranch> branches, bool mustChoose});
typedef TillTerms = ({
  bool available,
  bool serialSaleReady,
  bool testing,
  int? tax,
  TillScope? scope,
});

TillScope? _tillScope(Map data) {
  if (!data.containsKey('branches') && !data.containsKey('branchRequired')) {
    return null;
  }
  final branches = data['branches'];
  final requiredBranch = data['branchRequired'];
  if (branches is! List || requiredBranch is! bool || data['success'] != true) {
    throw const FormatException('Could not check till access.');
  }
  final ids = <String>{};
  final options = <ShopBranch>[];
  for (final row in branches) {
    final id = row is Map ? row['id'] : null;
    if (id is! String || id.trim().isEmpty || id != id.trim() || !ids.add(id)) {
      throw const FormatException('Invalid till branch.');
    }
    options.add(ShopBranch.fromJson(readMap(row)));
  }
  return (
    branches: List<ShopBranch>.unmodifiable(options),
    mustChoose: requiredBranch,
  );
}

/// A cedi amount in pesewas (integers, so the till never rounds a double).
int? pesewasOf(String? ghs2dp) {
  if (ghs2dp == null) return null;
  final m = RegExp(r'^(\d+)\.(\d{2})$').firstMatch(ghs2dp.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) * 100 + int.parse(m.group(2)!);
}

/// "GH₵ 52.50" from pesewas; "—" when unknown.
String ghsText(int? pesewas) {
  if (pesewas == null) return '—';
  final whole = (pesewas ~/ 100).toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return 'GH₵ $grouped.${(pesewas % 100).toString().padLeft(2, '0')}';
}

class TillProduct {
  const TillProduct({
    required this.id,
    required this.name,
    required this.pesewas,
    required this.soldOut,
    this.left,
    this.picture,
    this.groups = const [],
    this.countedGroup,
    this.leftBySize = const [],
    this.serialRequired = false,
    this.serialPolicyKnown = false,
    this.serialSaleReady = false,
  });
  final String id;
  final String name;

  /// Null when the shelf sent no cedi price: the tile shows "—" and cannot be
  /// sold.
  final int? pesewas;
  final bool soldOut;

  /// Units left, when they are counted.
  final int? left;
  final String? picture;

  /// What has to be, or can be, chosen: sizes first, then extras.
  final List<ChoiceGroup> groups;

  /// The group that is counted one by one, with what is left of each.
  final String? countedGroup;
  final List<SizeLeft> leftBySize;

  final bool serialRequired;
  final bool serialPolicyKnown;
  final bool serialSaleReady;

  bool get needsSerialReview =>
      serialRequired &&
      (!serialSaleReady || countedGroup != null || leftBySize.isNotEmpty);
  bool get sellable => pesewas != null && !soldOut && !needsSerialReview;
  bool get hasChoices => groups.any((g) => g.choices.isNotEmpty);

  /// How many are left of [choice] in [group]; null when that is not counted.
  int? leftOf(String group, String choice) => group != countedGroup
      ? null
      : leftBySize.where((s) => s.name == choice).firstOrNull?.left;

  /// How many are left of it with these [choices].
  int? leftWith(Map<String, Object> choices) {
    final size = choices[countedGroup];
    return (size is String ? leftOf(countedGroup!, size) : null) ?? left;
  }

  factory TillProduct.fromJson(Map<String, dynamic> j) => TillProduct(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    pesewas: pesewasOf(
      j['priceGhs'] is String ? j['priceGhs'] as String : null,
    ),
    soldOut: j['soldOut'] == true || '${j['stockState']}' == 'SOLD_OUT',
    left:
        readInt(j['stockLeft']) ??
        (j['counted'] == true ? readInt(j['stockQty']) : null),
    picture: _httpsUrl(j['imageUrl']),
    serialRequired: j['serialRequired'] == true,
    serialPolicyKnown: j['serialRequired'] is bool,
    serialSaleReady: j['serialSaleReady'] == true,
    groups: [
      ...ChoiceGroup.sizes(j['variants']),
      ...ChoiceGroup.extras(j['modifierGroups']),
    ],
    countedGroup: readText(j['countedGroup']),
    leftBySize: readList(
      j['stockBySize'],
      (s) => (name: readText(s['name']) ?? '', left: readInt(s['left']) ?? 0),
    ),
  );
}

class TillLine {
  const TillLine(this.product, this.qty, {this.choices = const {}, this.note});
  final TillProduct product;
  final int qty;

  /// By group: one name, or several for extras.
  final Map<String, Object> choices;

  /// What the kitchen or the packer reads beside it.
  final String? note;

  Iterable<String> get _names =>
      choices.values.expand((v) => v is List ? v.cast<String>() : ['$v']);

  /// "M, Card"; null when nothing was chosen.
  String? get words => choices.isEmpty ? null : _names.join(', ');

  /// The same product in another size is another line.
  String get id =>
      choices.isEmpty ? product.id : '${product.id}-${_names.join('-')}';

  /// One piece, with what the choices add.
  int get each {
    var sum = product.pesewas ?? 0;
    for (final g in product.groups) {
      final chosen = choices[g.name];
      for (final c in g.choices) {
        if (chosen == c.name || (chosen is List && chosen.contains(c.name))) {
          sum += pesewasOf(readCedis(c.adds)) ?? 0;
        }
      }
    }
    return sum;
  }

  int get pesewas => each * qty;

  TillLine copyWith({int? qty, String? Function()? note}) => TillLine(
    product,
    qty ?? this.qty,
    choices: choices,
    note: note == null ? this.note : note(),
  );
}

/// The basket as the sale and the customer's phone are sent it.
List<Map<String, Object>> saleItems(List<TillLine> lines) => [
  for (final l in lines)
    {
      'productId': l.product.id,
      'qty': l.qty,
      if (l.choices.isNotEmpty) 'variants': l.choices,
      'note': ?l.note,
    },
];

/// Serial numbers exist only in the counter's open cash review. The cart,
/// customer basket, printout and public receipt always use [saleItems].
String? tillSerialError(List<TillLine> lines, Map<int, List<String>> byLine) {
  final all = <String>[];
  for (final entry in byLine.entries) {
    if (entry.key < 0 ||
        entry.key >= lines.length ||
        !lines[entry.key].product.serialRequired) {
      return 'The basket changed. Check the items again.';
    }
  }
  for (final (index, line) in lines.indexed) {
    if (!line.product.serialRequired) continue;
    if (line.product.needsSerialReview) {
      return 'Serial sales are unavailable here.';
    }
    if (line.qty < 1 || line.qty > 50) {
      return 'Record 1 to 50 numbered units per item.';
    }
    final numbers = byLine[index] ?? const <String>[];
    final error = transferSerialError(numbers, line.qty);
    if (error != null) return '${line.product.name}. $error';
    all.addAll(numbers);
  }
  if (all.length > 100) return 'Record up to 100 numbered units per sale.';
  return all.isEmpty ? null : transferSerialError(all, all.length);
}

int _serialUnitCount(Map data) {
  if (!data.containsKey('serialUnitCount')) return 0;
  final count = data['serialUnitCount'];
  if (count is! int || count < 0 || count > 100) {
    throw const FormatException('The unit count could not be verified.');
  }
  return count;
}

/// The receipt that needs no paper: its link, and whether it is on a customer's
/// phone already.
typedef PhoneReceipt = ({String url, bool kept});

PhoneReceipt? _phoneReceipt(Object? said) {
  final j = readMap(said);
  final url = _httpsUrl(j['url']);
  return url == null ? null : (url: url, kept: j['kept'] == true);
}

class TillCartState {
  const TillCartState({this.lines = const [], this.saleKey = ''});
  final List<TillLine> lines;

  /// One key per logical sale. It changes whenever the basket changes, so a
  /// retry of the same sale is the same sale and a different basket is not.
  final String saleKey;

  int get count => lines.fold(0, (n, l) => n + l.qty);
  int get pesewas => lines.fold(0, (n, l) => n + l.pesewas);
  bool get isEmpty => lines.isEmpty;
}

class TillCart extends StateNotifier<TillCartState> {
  TillCart() : super(const TillCartState());

  int _n = 0;
  String _key() => 'till-${DateTime.now().microsecondsSinceEpoch}-${_n++}';

  /// How many of the product are in the basket, in this size when sizes are
  /// counted.
  int _have(TillLine line) => state.lines
      .where(
        (l) =>
            l.product.id == line.product.id &&
            l.choices[l.product.countedGroup] ==
                line.choices[line.product.countedGroup],
      )
      .fold(0, (n, l) => n + l.qty);

  bool _fits(TillLine line) {
    if (line.product.serialRequired &&
        state.lines
                .where((l) => l.product.serialRequired)
                .fold<int>(0, (n, l) => n + l.qty) >=
            100) {
      return false;
    }
    final left = line.product.leftWith(line.choices);
    return left == null || _have(line) + 1 <= left;
  }

  /// Adds one. Returns false (and adds nothing) when the product cannot be
  /// sold or the basket would pass what the shelf says is left.
  bool add(TillProduct p, [Map<String, Object> choices = const {}]) {
    if (!p.sellable) return false;
    final line = TillLine(p, 1, choices: choices);
    final i = state.lines.indexWhere((l) => l.id == line.id);
    if ((i < 0 ? 0 : state.lines[i].qty) >= 50 || !_fits(line)) return false;
    final lines = [...state.lines];
    if (i < 0) {
      lines.add(line);
    } else {
      lines[i] = lines[i].copyWith(qty: lines[i].qty + 1);
    }
    state = TillCartState(lines: lines, saleKey: _key());
    return true;
  }

  void change(TillLine line, int by) {
    final i = state.lines.indexWhere((l) => l.id == line.id);
    if (i < 0) return;
    final q = state.lines[i].qty + by;
    final lines = [...state.lines];
    if (q <= 0) {
      lines.removeAt(i);
    } else if (by < 0 || (q <= 50 && _fits(lines[i]))) {
      lines[i] = lines[i].copyWith(qty: q);
    } else {
      return;
    }
    state = TillCartState(lines: lines, saleKey: lines.isEmpty ? '' : _key());
  }

  void write(TillLine line, String? note) {
    final said = note?.trim();
    state = TillCartState(
      lines: [
        for (final l in state.lines)
          l.id == line.id
              ? l.copyWith(note: () => (said ?? '').isEmpty ? null : said)
              : l,
      ],
      saleKey: _key(),
    );
  }

  void clear() => state = const TillCartState();
}

/// One basket per store: a basket never follows the cashier to another store.
final tillCartProvider = StateNotifierProvider.autoDispose
    .family<TillCart, TillCartState, String?>((ref, workplaceId) {
      ref.watch(authProvider.select((a) => a.user?.id));
      return TillCart();
    });

/// All applicable lines on the till's settlement response. The service rounds
/// each line to eight decimal places, then to pesewas, both half up.
int? tillTaxPesewas(int subtotal, Object? rules) {
  if (subtotal < 0 || rules is! List) return null;
  var total = BigInt.zero;
  for (final rule in rules) {
    if (rule is! Map || rule['value'] is! String) return null;
    final m = RegExp(
      r'^(\d{1,16})(?:\.(\d{1,8}))?$',
    ).firstMatch(rule['value'] as String);
    if (m == null) return null;
    final value = BigInt.parse(m[1]! + (m[2] ?? '').padRight(8, '0'));
    final scaled = switch (rule['type']) {
      'FLAT' => value,
      'PERCENTAGE' =>
        (BigInt.from(subtotal) * value + BigInt.from(5000)) ~/
            BigInt.from(10000),
      _ => null,
    };
    if (scaled == null) return null;
    total += (scaled + BigInt.from(500000)) ~/ BigInt.from(1000000);
  }
  if (total + BigInt.from(subtotal) > BigInt.from(9007199254740991)) {
    return null;
  }
  return total.toInt();
}

class TillReceipt {
  const TillReceipt({
    required this.orderRef,
    required this.pesewas,
    required this.method,
    required this.lines,
    this.cashGiven,
    this.tax,
    this.change,
    this.orderId,
    this.onPhone,
    this.serialUnitCount = 0,
  });

  final int serialUnitCount;

  /// Null when the server gave none.
  final PhoneReceipt? onPhone;

  /// Names the sale when it has to be undone.
  final String? orderId;
  final String orderRef;
  final int? pesewas;
  final String method;
  final List<TillLine> lines;
  final int? cashGiven;
  final int? tax;
  final int? change;
}

/// A sale that was made at the till.
class TillSale {
  const TillSale({
    required this.id,
    required this.words,
    this.amountGhs,
    this.at,
    this.customer,
    this.serialUnitCount = 0,
  });

  final int serialUnitCount;

  final String id;

  /// The first name of whoever had this basket on their phone.
  final String? customer;

  /// "2 × Milk, Bread".
  final String words;
  final String? amountGhs;
  final DateTime? at;

  factory TillSale.fromJson(Map<String, dynamic> j) {
    final items = readList(j['items'], (i) {
      final n = readInt(i['quantity']) ?? 1;
      final name = readText(i['name']) ?? 'An item';
      return n == 1 ? name : '$n × $name';
    });
    return TillSale(
      serialUnitCount: _serialUnitCount(j),
      id: '${j['id']}',
      words: items.isEmpty ? '${j['orderRef']}' : items.join(', '),
      amountGhs: j['currency'] == 'GHS' ? readCedis(j['amountGhs']) : null,
      at: readTime(j['createdAt']),
      customer: readText(readMap(j['tillCustomer'])['name']),
    );
  }
}

/// A sale taken back: what to hand to the customer, and what went back on the
/// shelf by itself.
class UndoneSale {
  const UndoneSale({
    this.giveBackGhs,
    this.putBack = const [],
    this.countByHand = const [],
  });

  final String? giveBackGhs;
  final List<String> putBack;

  /// These the server could not put back: somebody counts them.
  final List<String> countByHand;

  static String _line(Map<String, dynamic> j) {
    final name = [readText(j['name']) ?? 'An item', ?readText(j['size'])];
    return '${readInt(j['units']) ?? 1} × ${name.join(', ')}';
  }

  factory UndoneSale.fromJson(Map<String, dynamic> j) => UndoneSale(
    giveBackGhs: readCedis(j['giveBackGhs']),
    putBack: readList(j['putBack'], _line),
    countByHand: readList(j['countByHand'], _line),
  );
}

class PaymentIntent {
  const PaymentIntent({
    required this.id,
    required this.method,
    required this.status,
    required this.pesewas,
    required this.customerLabel,
    this.orderRef,
  });
  final String id;
  final String method;

  /// WAITING, PAID or CANCELLED. Only PAID is a sale.
  final String status;
  final int? pesewas;
  final String customerLabel;
  final String? orderRef;

  bool get paid => status == 'PAID';
  bool get waiting => status == 'WAITING';

  factory PaymentIntent.fromJson(Map<String, dynamic> j) => PaymentIntent(
    id: '${j['id']}',
    method: '${j['method']}',
    status: '${j['status']}',
    pesewas: pesewasOf(j['amount']?.toString()),
    customerLabel: '${j['customerLabel'] ?? ''}',
    orderRef: j['orderRef']?.toString(),
  );
}

class StockItem {
  const StockItem({
    required this.id,
    required this.name,
    this.stock,
    this.reserved,
    this.threshold,
    this.sku,
    this.photoUrl,
  });
  final String id;
  final String name;

  /// Null means not counted yet: the row shows "—".
  final int? stock;
  // The server already deducts these units when an app order is placed.
  final int? reserved;
  String get reservationLabel =>
      'Set aside for orders: ${reserved ?? '\u2014'}';
  final int? threshold;
  final String? sku;

  /// The product's first picture; null when it has none or none was sent.
  final String? photoUrl;

  bool get low => stock != null && stock! <= (threshold ?? 5);

  factory StockItem.fromJson(Map<String, dynamic> j) => StockItem(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    stock: j['stockQty'] is num ? (j['stockQty'] as num).toInt() : null,
    reserved: switch ((j['stockQty'], j['reservedQty'])) {
      (int stock, int held) when held >= 0 && stock >= 0 => held,
      _ => null,
    },
    threshold: j['lowStockThreshold'] is num
        ? (j['lowStockThreshold'] as num).toInt()
        : null,
    sku: j['sku']?.toString(),
    photoUrl: _httpsUrl(
      j['imageUrls'] is List
          ? (j['imageUrls'] as List).whereType<String>().firstOrNull
          : null,
    ),
  );
}

String? _httpsUrl(Object? value) =>
    value is String && value.startsWith('https://') ? value : null;

int? _whole(Object? value) => value is num ? value.toInt() : null;

/// What the history can be narrowed to, in the server's words.
enum StockHistoryKind {
  all('All', null),
  sales('Sales', 'SALE'),
  received('Received', 'RECEIPT'),
  counts('Counts', 'COUNT');

  const StockHistoryKind(this.label, this.type);
  final String label;
  final String? type;
}

/// Never reconstruct old receipt details from today's product or branch.
List<String> _batchNotes(Object? raw, Object? units) {
  if (raw is! Map || units is! int || units <= 0) return const [];
  final outlet = raw['locationName'];
  final rows = raw['batches'];
  final serials = raw['serialNumbers'];
  final labels = <String>[];
  if (serials != null) {
    if (serials is! List || serials.length != units || units > 100) {
      return const [];
    }
    final seen = <String>{};
    for (final value in serials) {
      if (value is! String ||
          value.isEmpty ||
          value.length > 64 ||
          value != value.trim() ||
          RegExp(r'[^\x20-\x7e]').hasMatch(value) ||
          !seen.add(value.toUpperCase())) {
        return const [];
      }
    }
    labels.add(
      units == 1 ? 'Serial ${serials.single}' : '$units serials recorded',
    );
    if (!raw.containsKey('batches') &&
        outlet is String &&
        outlet.trim().isNotEmpty) {
      return [outlet, ...labels];
    }
  }
  if (outlet is! String ||
      outlet.trim().isEmpty ||
      rows is! List ||
      rows.isEmpty ||
      rows.length > 100) {
    return const [];
  }
  final notes = [outlet, ...labels];
  var remaining = units;
  for (final row in rows) {
    if (row is! Map) return const [];
    final n = row['quantity'];
    if (n is! int || n <= 0 || n > remaining) return const [];
    remaining -= n;
    final size = row['size'], code = row['batch'], date = row['bestBefore'];
    if (code == null && date == null) return const [];
    if (code != null && (code is! String || code.trim().isEmpty)) {
      return const [];
    }
    if (date != null &&
        (date is! String ||
            date.length != 10 ||
            DateTime.tryParse(date)?.toIso8601String().split('T').first !=
                date)) {
      return const [];
    }
    notes.add(
      [
        if (size is String) size,
        n == 1 ? '1 unit' : '$n units',
        if (code != null) 'Batch $code',
        if (date != null) 'Best before $date',
      ].join(' · '),
    );
  }
  return remaining == 0 ? notes : const [];
}

/// One product in a movement.
class StockMovementLine {
  const StockMovementLine({
    required this.effect,
    this.name,
    this.photoUrl,
    this.change,
    this.before,
    this.after,
    this.packs,
    this.batchNotes = const [],
  });
  final List<String> batchNotes;
  final String? packs;
  final String? name;
  final String? photoUrl;

  /// Single units in (+) or out (−); null when the server does not know.
  final int? change;

  /// The product's own figure around the movement, when it was recorded.
  final int? before;
  final int? after;

  /// APPLIED, NOT_TRACKED, NOT_LINKED or UNKNOWN: what the server can prove
  /// about the product's figure.
  final String effect;

  factory StockMovementLine.fromJson(Map<String, dynamic> j) =>
      StockMovementLine(
        name: j['name']?.toString(),
        photoUrl: _httpsUrl(j['photoUrl']),
        change: _whole(j['change']),
        before: _whole(j['before']),
        after: _whole(j['after']),
        effect: '${j['effect'] ?? 'UNKNOWN'}',
        batchNotes: _batchNotes(j['receiptTrace'], j['change']),
        packs: switch (j['packs']) {
          {'count': int count, 'size': int size} when count > 0 && size > 1 =>
            '$count ${count == 1 ? 'pack' : 'packs'} of $size',
          _ => null,
        },
      );
}

/// A sale, an ended order, a delivery, a count or a correction.
class StockMovement {
  const StockMovement({
    required this.id,
    required this.kind,
    required this.held,
    required this.lines,
    required this.lineCount,
    this.at,
    this.ref,
    this.supplier,
    this.transferKind,
    this.by,
  });
  final String id;
  final String kind;
  final DateTime? at;
  final String? ref;
  final String? supplier;
  final String? transferKind;
  final String? by;

  /// An app order not paid yet: its units are set aside, not sold.
  final bool held;
  final List<StockMovementLine> lines;

  /// Every line of the document; a long one sends only the first of them.
  final int lineCount;

  factory StockMovement.fromJson(Map<String, dynamic> j) {
    final lines = [
      for (final l in (j['lines'] as List? ?? const []))
        if (l is Map) StockMovementLine.fromJson(Map<String, dynamic>.from(l)),
    ];
    return StockMovement(
      id: '${j['id']}',
      kind: '${j['kind']}',
      at: DateTime.tryParse('${j['at']}'),
      ref: j['ref']?.toString(),
      supplier: j['supplier']?.toString(),
      transferKind: j['transferKind']?.toString(),
      by: j['by']?.toString(),
      held: j['held'] == true,
      lines: lines,
      lineCount: _whole(j['lineCount']) ?? lines.length,
    );
  }
}

class StockMovementPage {
  const StockMovementPage(this.movements, this.nextCursor);
  final List<StockMovement> movements;

  /// Null when this is the end.
  final String? nextCursor;
}

/// What to tell the person at the counter when a call failed.
String tillErrorText(
  Object e, {
  String fallback = 'The till could not do that.',
}) {
  if (e is ApiException) {
    if (e.code == 'AMBIGUOUS_BARCODE') {
      return 'Several items share that barcode. Type SKU: followed by the exact SKU.';
    }
    if (e.code == 'OUTLET_REQUIRED' || e.code == 'OUTLET_FORBIDDEN') {
      return 'Choose an authorised branch at the till first.';
    }
    if (e.statusCode == 404 && (e.code == null || e.code == 'NOT_FOUND')) {
      return 'This store’s server does not do that yet. Nothing was charged.';
    }
    final m = e.message.trim();
    return m.isEmpty ? fallback : m;
  }
  return 'Not reachable. Nothing was charged.';
}

class TillService {
  TillService(this._api, {this.workplaceId});
  final ApiClient _api;

  /// The store this till sells for. Named on every staff call; the shelf is a
  /// public read of the store its path names.
  final String? workplaceId;

  /// Read inside each call, so a malformed id fails that call and is never
  /// sent as "no store named".
  Map<String, String>? get _headers => workplaceHeaders(workplaceId);

  Map<String, dynamic> _map(String body) {
    final d = jsonDecode(body);
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  /// Everything this store sells at [branchId], or at its only branch.
  Future<List<TillProduct>> shelf({String? branchId}) async {
    // It comes in pages. A partial list would make a barcode look unknown and
    // hide dishes from menu searches.
    final products = <String, TillProduct>{};
    final cursors = <String>{};
    String? cursor;
    while (true) {
      final path = Uri(
        path: '/business-os/pos/products',
        queryParameters: {
          'limit': '50',
          'branchId': ?branchId,
          'cursor': ?cursor,
        },
      );
      final res = await _api.get(path.toString(), headers: _headers);
      final page = _map(res.body);
      final rows = page['products'];
      if (res.statusCode != 200 ||
          page['success'] == false ||
          rows is! List ||
          (page.containsKey('hasMore') && page['hasMore'] is! bool)) {
        throw const FormatException('The catalogue could not be read.');
      }
      final before = products.length;
      for (final row in rows) {
        if (row is! Map<String, dynamic> ||
            row['id'] is! String ||
            (row.containsKey('serialRequired') &&
                row['serialRequired'] is! bool) ||
            (row['id'] as String).trim().isEmpty) {
          throw const FormatException('Missing product identifier.');
        }
        final item = TillProduct.fromJson(row);
        products[item.id] = item;
      }
      final next = page['nextCursor'];
      if (page['hasMore'] == false ||
          (page['hasMore'] == null && next == null)) {
        return products.values.toList(growable: false);
      }
      if (next is! String ||
          next.trim().isEmpty ||
          next.length > 200 ||
          !cursors.add(next) ||
          before == products.length) {
        throw const FormatException('The catalogue page did not advance.');
      }
      cursor = next;
    }
  }

  /// Whether this till takes sales, and whether they are only tests (one of
  /// Azaman's own testing businesses).
  Future<TillTerms> cashTerms(
    int subtotal, {
    bool includeBranches = false,
  }) async {
    final res = await _api.get(
      includeBranches
          ? '/business-os/pos/settlement?includeTax=1&includeBranches=1'
          : '/business-os/pos/settlement?includeTax=1',
      headers: _headers,
    );
    final data = _map(res.body);
    final methods = data['methods'];
    final available =
        data['success'] == true &&
        data['available'] == true &&
        data['currency'] == 'GHS' &&
        methods is List &&
        methods.contains('CASH');
    return (
      available: available,
      scope: includeBranches ? _tillScope(data) : null,
      serialSaleReady: available && data['serialSaleReady'] == true,
      testing: available && data['testing'] == true,
      tax: available ? tillTaxPesewas(subtotal, data['taxRules']) : null,
    );
  }

  /// A branch can share the same barcode with another branch. Only a true
  /// miss can fall back to SKU. An ambiguous or forbidden result must stop.
  Future<StockItem?> lookup(
    String code, {
    String? locationId,
    bool exactSku = false,
  }) async {
    if (locationId != null && locationId.trim().isEmpty) {
      throw const FormatException('Select a branch.');
    }
    Future<StockItem?> find(String field) async {
      final path = Uri(
        path: '/business-os/retail/products/lookup',
        queryParameters: {field: code, 'locationId': ?locationId},
      );
      try {
        final res = await _api.get(path.toString(), headers: _headers);
        if (res.statusCode == 404) return null;
        if (res.statusCode != 200) {
          throw ApiException(
            statusCode: res.statusCode,
            message: 'Could not check that code.',
          );
        }
        final row = _map(res.body);
        if (row['id'] is! String ||
            (row['id'] as String).trim().isEmpty ||
            (locationId != null &&
                row['locationId'] != null &&
                row['locationId'] != locationId) ||
            (row[field] != null && row[field] != code) ||
            (exactSku && row['sku'] != code)) {
          throw const FormatException('Unexpected product returned.');
        }
        return StockItem.fromJson(row);
      } on ApiException catch (e) {
        if (e.statusCode == 404) return null;
        rethrow;
      }
    }

    if (exactSku) return find('sku');
    final product = await find('barcode');
    if (product != null || code.length > 50) return product;
    return find('sku');
  }

  Future<List<StockItem>> lowStock() async {
    final res = await _api.get(
      '/business-os/retail/low-stock',
      headers: _headers,
    );
    return [
      for (final p in (_map(res.body)['items'] as List? ?? const []))
        if (p is Map) StockItem.fromJson(Map<String, dynamic>.from(p)),
    ];
  }

  /// What moved at this store, newest first, a page at a time.
  Future<StockMovementPage> stockMovements({
    StockHistoryKind kind = StockHistoryKind.all,
    String? cursor,
  }) async {
    final query = {'type': ?kind.type, 'cursor': ?cursor};
    final res = await _api.get(
      Uri(
        path: '/business-os/retail/stock-movements',
        queryParameters: query.isEmpty ? null : query,
      ).toString(),
      headers: _headers,
    );
    final body = _map(res.body);
    // An answer that is not a history is a failure, never "nothing moved".
    final rows = body['movements'];
    if (body['success'] != true || rows is! List) {
      throw const FormatException('The stock history could not be read.');
    }
    return StockMovementPage([
      for (final m in rows)
        if (m is Map) StockMovement.fromJson(Map<String, dynamic>.from(m)),
    ], body['nextCursor']?.toString());
  }

  Future<StockItem> setCount(
    String productId,
    int count, {
    required int? expectedStockQty,
  }) async {
    final res = await _api.patch(
      '/business-os/retail/products/$productId/barcode',
      body: {'stockQty': count, 'expectedStockQty': expectedStockQty},
      headers: _headers,
    );
    final result = _map(res.body);
    final product = result['product'];
    if (res.statusCode != 200 ||
        result['success'] != true ||
        product is! Map<String, dynamic> ||
        product['id'] != productId ||
        product['stockQty'] != count) {
      throw const FormatException('Stock update unconfirmed.');
    }
    return StockItem.fromJson(product);
  }

  /// PROPOSED: a count a cashier cannot apply, sent to a manager.
  Future<void> sendCount(String productId, int count) async {
    await _api.post('/business-os/retail/count-requests', {
      'productId': productId,
      'counted': count,
    }, headers: _headers);
  }

  String _money(int pesewas) =>
      '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

  Future<TillReceipt> cash({
    required List<TillLine> lines,
    required int given,
    required String key,
    String? branchId,
    String? liveBasketId,
    Map<int, List<String>> serialsByLine = const {},
  }) async {
    final error = tillSerialError(lines, serialsByLine);
    if (error != null) throw FormatException(error);
    if (serialsByLine.isNotEmpty && readText(branchId) == null) {
      throw const FormatException('Select a branch for numbered items.');
    }
    final items = saleItems(lines);
    var serialCount = 0;
    for (final entry in serialsByLine.entries) {
      items[entry.key]['serialNumbers'] = List<String>.of(entry.value);
      serialCount += entry.value.length;
    }
    final res = await _api.post('/business-os/pos/order', {
      'items': items,
      'paymentMethod': 'CASH',
      'cashGiven': _money(given),
      'locationId': ?branchId,
      'liveBasketId': ?liveBasketId,
      'idempotencyKey': key,
    }, headers: _headers);
    final b = _map(res.body);
    final order = b['order'] is Map ? b['order'] as Map : const {};
    final ref = order['orderRef'];
    final total = pesewasOf(b['computedGrand']?.toString());
    final change = pesewasOf(b['change']?.toString());
    if (b['success'] != true ||
        b['currency'] != 'GHS' ||
        order['status'] != 'COMPLETED' ||
        _serialUnitCount(b) != serialCount ||
        (serialCount > 0 &&
            (readText(order['id']) == null ||
                (branchId != null && order['locationId'] != branchId))) ||
        (order['locationId'] != null &&
            branchId != null &&
            order['locationId'] != branchId) ||
        ref is! String ||
        ref.trim().isEmpty ||
        total == null ||
        change == null ||
        (b['duplicate'] != true && total + change != given)) {
      throw const FormatException('The till did not confirm the sale.');
    }
    return TillReceipt(
      serialUnitCount: serialCount,
      orderRef: ref,
      pesewas: total,
      method: 'CASH',
      lines: lines,
      cashGiven: total + change,
      tax: pesewasOf(b['computedTax']?.toString()),
      change: change,
      orderId: readText(order['id']),
      onPhone: _phoneReceipt(b['receipt']),
    );
  }

  /// The receipt of a sale that was made before.
  Future<PhoneReceipt?> receiptOf(String orderId) async {
    final res = await _api.get(
      '/business-os/pos/orders/${Uri.encodeComponent(orderId)}/receipt',
      headers: _headers,
    );
    return _phoneReceipt(_map(res.body)['receipt']);
  }

  /// Takes back a sale made at the till. Somebody else having done it already
  /// gives the same answer.
  Future<UndoneSale> undo(
    String orderId, {
    required String reason,
    int serialUnitCount = 0,
    List<String> returnedSerialNumbers = const [],
  }) async {
    if (serialUnitCount != 0 || returnedSerialNumbers.isNotEmpty) {
      final error = transferSerialError(returnedSerialNumbers, serialUnitCount);
      if (error != null) throw FormatException(error);
    }
    final res = await _api
        .post('/business-os/pos/orders/${Uri.encodeComponent(orderId)}/undo', {
          'reason': reason,
          if (serialUnitCount > 0)
            'returnedSerialNumbers': List<String>.of(returnedSerialNumbers),
        }, headers: _headers);
    final b = _map(res.body);
    final order = readMap(b['order']);
    if (b['success'] != true ||
        order['status'] != 'CANCELLED' ||
        _serialUnitCount(b) != serialUnitCount ||
        (serialUnitCount > 0 && order['id'] != orderId)) {
      throw const FormatException('The till did not confirm this.');
    }
    return UndoneSale.fromJson(b);
  }

  /// Sales made at the till, newest first. The server's list holds every kind
  /// of order; only the till's own are kept.
  Future<({List<TillSale> sales, String? next})> sales({String? after}) async {
    final sales = <TillSale>[];
    var cursor = after;
    // An online shop may have pages without one till sale.
    for (var page = 0; page < 5; page++) {
      final res = await _api.get(
        Uri(
          path: '/business/orders',
          queryParameters: {
            'status': 'COMPLETED',
            'limit': '50',
            'cursor': ?cursor,
          },
        ).toString(),
        headers: _headers,
      );
      final b = _map(res.body);
      if (b['success'] != true || b['orders'] is! List) {
        throw const FormatException('The sales could not be read.');
      }
      sales.addAll([
        for (final o in b['orders'] as List)
          if (o is Map && '${o['orderRef']}'.startsWith('POS-'))
            TillSale.fromJson(o.cast<String, dynamic>()),
      ]);
      cursor = b['hasMore'] == true ? readText(b['nextCursor']) : null;
      if (cursor == null || sales.length >= 20) break;
    }
    return (sales: sales, next: cursor);
  }

  /// PROPOSED: a Mobile Money prompt or an Azaman code sale.
  Future<PaymentIntent> startIntent({
    required List<TillLine> lines,
    required String method,
    String? phone,
    required String key,
  }) async {
    if (lines.any((line) => line.product.serialRequired)) {
      throw const FormatException('Record numbered units at the cash counter.');
    }
    final res = await _api.post('/business-os/pos/payment-intents', {
      'items': saleItems(lines),
      'method': method,
      if (phone != null) 'phone': phone,
      'idempotencyKey': key,
    }, headers: _headers);
    return PaymentIntent.fromJson(
      Map<String, dynamic>.from(_map(res.body)['intent'] as Map),
    );
  }

  Future<PaymentIntent> intent(String id) async {
    final res = await _api.get(
      '/business-os/pos/payment-intents/$id',
      headers: _headers,
    );
    return PaymentIntent.fromJson(
      Map<String, dynamic>.from(_map(res.body)['intent'] as Map),
    );
  }

  Future<void> cancelIntent(String id) async {
    await _api.post(
      '/business-os/pos/payment-intents/$id/cancel',
      const <String, dynamic>{},
      headers: _headers,
    );
  }

  Future<void> resendIntent(String id) async {
    await _api.post(
      '/business-os/pos/payment-intents/$id/resend',
      const <String, dynamic>{},
      headers: _headers,
    );
  }
}

/// The till of one store, by BusinessProfile.id (null: the server's default).
final tillServiceProvider = Provider.autoDispose.family<TillService, String?>((
  ref,
  workplaceId,
) {
  ref.watch(authProvider.select((a) => a.user?.id));
  return TillService(ref.watch(apiClientProvider), workplaceId: workplaceId);
});

/// Whether the till of this store takes sales, asked when it is opened.
final tillDoorProvider = FutureProvider.autoDispose.family<TillTerms, String?>(
  (ref, workplaceId) => ref
      .watch(tillServiceProvider(workplaceId))
      .cashTerms(0, includeBranches: true),
);
