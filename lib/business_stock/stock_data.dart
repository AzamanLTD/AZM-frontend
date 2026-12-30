// lib/business_stock/stock_data.dart
// =============================================================================
// WHAT IS ON THE SHELF AND WHAT IS ON ITS WAY, for whoever looks after it.
//
//   GET    /business-os/retail/low-stock                       running low
//   GET    /business-os/retail/suppliers                       who we buy from
//   POST   /business-os/retail/suppliers                       a new one
//   PATCH, DELETE /business-os/retail/suppliers/:id            put right, gone
//   GET, POST /business-os/retail/suppliers/:id/statement      bills and payments
//   GET    /business-os/retail/purchase-orders                 the orders
//   POST   /business-os/retail/purchase-orders                 order goods
//   PATCH  /business-os/retail/purchase-orders/:id             came, or not
//   GET    /business-os/retail/stock-counts                    the counts
//   POST   /business-os/retail/stock-counts                    start one
//   PATCH  /business-os/retail/stock-counts/:id/items/:item    one counted
//   POST   /business-os/retail/stock-counts/:id/reconcile      put in place
//
// Costs are cedis, as the digits the server sent. What came goes on the shelf
// once, on the server. A count is sent with the figure the person was shown,
// so something sold while they counted is never lost.
// =============================================================================

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';

@immutable
class Supplier {
  const Supplier({
    required this.id,
    required this.name,
    this.person,
    this.phone,
    this.email,
    this.place,
    this.notes,
    this.hidden = false,
  });

  final String id;
  final String name;

  /// Who to ask for.
  final String? person;
  final String? phone;
  final String? email;
  final String? place;
  final String? notes;

  /// Kept because of old orders, not offered any more.
  final bool hidden;

  static Supplier? read(Json j) {
    final id = readText(j['id']);
    if (id == null) return null;
    return Supplier(
      id: id,
      name: readText(j['name']) ?? '—',
      person: readText(j['contactName']),
      phone: readText(j['phone']),
      email: readText(j['email']),
      place: readText(j['address']),
      notes: readText(j['notes']),
      hidden: j['isActive'] == false,
    );
  }
}

enum SupplierEntryKind {
  invoice('INVOICE', 'Invoice'),
  payment('PAYMENT', 'Payment');

  const SupplierEntryKind(this.code, this.label);
  final String code;
  final String label;
}

typedef SupplierEntry = ({
  String id,
  SupplierEntryKind kind,
  int pesewas,
  String reference,
  DateTime createdAt,
});

/// The first page must be read again before continuing through the ledger.
class SupplierStatementChanged implements Exception {
  const SupplierStatementChanged();
}

/// The totals cover the full statement. Purchase orders never enter this sum.
class SupplierStatement {
  const SupplierStatement._(
    this.supplierId,
    this.billed,
    this.paid,
    this.outstanding,
    this.entries,
    this.hasMore,
    this.nextCursor,
  );

  final String supplierId;
  final String? nextCursor;
  final int billed, paid, outstanding;
  final List<SupplierEntry> entries;
  final bool hasMore;

  static const _invalid = FormatException(
    'Check the supplier statement again.',
  );

  static bool validReference(String value) =>
      value.trim().isNotEmpty &&
      value.trim().length <= 80 &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value);

  static int _money(Object? value) {
    if (value is! String || !RegExp(r'^\d{1,16}\.\d{2}$').hasMatch(value)) {
      throw _invalid;
    }
    final amount = pesewasOf(value)!;
    // Web integers past this point can lose a pesewa before comparison.
    if (kIsWeb && amount > 9007199254740991) throw _invalid;
    return amount;
  }

  /// A positive difference means the supplier reports more due. Compare
  /// against the full balance even when only the latest entries are visible.
  int? differenceFromSupplier(String amount) {
    try {
      return _money(readCedis(amount)) - outstanding;
    } on FormatException {
      return null;
    }
  }

  static SupplierEntry _entry(Json row, String supplierId) {
    final id = row['id'], reference = row['reference'];
    final kind = SupplierEntryKind.values
        .where((k) => k.code == row['kind'])
        .firstOrNull;
    final pesewas = _money(row['amountGhs']);
    final at = readTime(row['createdAt']);
    if ((row.containsKey('supplierId') && row['supplierId'] != supplierId) ||
        id is! String ||
        id.trim().isEmpty ||
        kind == null ||
        pesewas == 0 ||
        pesewas > 999999999999 ||
        reference is! String ||
        !validReference(reference) ||
        at == null) {
      throw _invalid;
    }
    return (
      id: id,
      kind: kind,
      pesewas: pesewas,
      reference: reference,
      createdAt: at,
    );
  }

  factory SupplierStatement.read(
    Json row,
    String supplierId, {
    SupplierStatement? previous,
  }) {
    final billed = _money(row['billedGhs']);
    final paid = _money(row['paidGhs']);
    final outstanding = _money(row['outstandingGhs']);
    final raw = row['entries'], more = row['hasMore'];
    if (row['supplierId'] != supplierId ||
        billed - paid != outstanding ||
        raw is! List ||
        raw.length > 50 ||
        more is! bool) {
      throw _invalid;
    }
    final page = readList(raw, (item) => _entry(item, supplierId));
    final cursor = row['nextCursor'];
    if (page.length != raw.length ||
        ((more || previous != null) && page.isEmpty) ||
        (cursor != null &&
            (cursor is! String || !more || cursor != page.last.id)) ||
        (more &&
            cursor == null &&
            (previous != null || row.containsKey('nextCursor')))) {
      throw _invalid;
    }
    if (previous != null) {
      if (previous.supplierId != supplierId || previous.nextCursor == null) {
        throw _invalid;
      }
      if (previous.billed != billed ||
          previous.paid != paid ||
          previous.outstanding != outstanding) {
        throw const SupplierStatementChanged();
      }
    }
    // Legacy first pages can have hasMore without a cursor. Keep their
    // verified totals, but never guess a continuation token.
    final entries = [...?previous?.entries, ...page];
    final seen = <String>{};
    SupplierEntry? newer;
    var invoices = 0, payments = 0;
    for (final entry in entries) {
      if (!seen.add(entry.id)) throw _invalid;
      // Before cursor support the server did not break ties by id.
      if ((previous != null || row.containsKey('nextCursor')) &&
          newer != null &&
          (entry.createdAt.isAfter(newer.createdAt) ||
              (entry.createdAt.isAtSameMomentAs(newer.createdAt) &&
                  entry.id.compareTo(newer.id) >= 0))) {
        throw _invalid;
      }
      newer = entry;
      if (entry.kind == SupplierEntryKind.invoice) {
        invoices += entry.pesewas;
      } else {
        payments += entry.pesewas;
      }
    }
    if (invoices > billed ||
        payments > paid ||
        (!more && (invoices != billed || payments != paid))) {
      throw _invalid;
    }
    return SupplierStatement._(
      supplierId,
      billed,
      paid,
      outstanding,
      List.unmodifiable(entries),
      more,
      cursor as String?,
    );
  }
}

// Never truncate a fractional or missing server quantity to a shelf count.
int? _quantity(Object? value) {
  final n = int.tryParse('$value');
  return n == null || n < 0 ? null : n;
}

/// One thing on an order.
@immutable
class OrderLine {
  const OrderLine({
    required this.id,
    required this.name,
    required this.count,
    this.goodId,
    this.inPack,
    this.came,
    this.cost,
    this.picture,
    this.sizes,
    this.traceOutlet,
    this.serialsAllowed = false,
  });

  final String id;
  final String? goodId;
  final String name;

  /// How many were ordered: packs when [inPack] is set.
  final int count;

  /// How many are in one pack.
  final int? inPack;

  /// How many came, counted like [count]. Null when nobody said.
  final int? came;

  /// What one of [count] costs.
  final String? cost;
  final String? picture;

  /// The sizes to share out what came, for a good counted by size.
  final List<String>? sizes;

  /// Only an open line bound to a single stock location can carry a batch.
  final ({String id, String name})? traceOutlet;
  final bool serialsAllowed;

  int units(int of) => of * (inPack ?? 1);

  static OrderLine? read(Json j) {
    final id = readText(j['id']), count = _quantity(j['quantity']);
    final pack = _quantity(j['unitsPerPack']),
        came = _quantity(j['receivedQty']);
    if (id == null ||
        count == null ||
        count == 0 ||
        (j['unitsPerPack'] != null && (pack == null || pack == 0)) ||
        (j['receivedQty'] != null && (came == null || came > count))) {
      return null;
    }
    final trace = readMap(j['receiptTrace']);
    final locationId = trace['locationId'],
        locationName = trace['locationName'];
    return OrderLine(
      serialsAllowed: trace['serialsAllowed'] == true,
      traceOutlet:
          locationId is String &&
              locationId.trim().isNotEmpty &&
              locationName is String &&
              locationName.trim().isNotEmpty
          ? (id: locationId, name: locationName.trim())
          : null,
      id: id,
      goodId: readText(j['productId']),
      name: readText(j['productName']) ?? '—',
      count: count,
      inPack: pack,
      came: came,
      cost: readCedis(j['unitCostGhs']),
      picture: readText(j['photoUrl']),
      sizes: j['sizes'] is List ? readTexts(j['sizes']) : null,
    );
  }
}

enum OrderState { draft, onTheWay, came, cancelled }

@immutable
class GoodsOrder {
  const GoodsOrder({
    required this.id,
    required this.number,
    required this.state,
    required this.lines,
    this.supplier,
    this.total,
    this.made,
    this.expected,
    this.cameAt,
    this.notes,
  });

  final String id;
  final String number;
  final OrderState state;
  final List<OrderLine> lines;
  final Supplier? supplier;

  /// Null for an order that was not made in cedis.
  final String? total;
  final DateTime? made;

  /// A day, not a moment.
  final DateTime? expected;
  final DateTime? cameAt;
  final String? notes;

  bool get open => state == OrderState.onTheWay || state == OrderState.draft;
  String get from => supplier?.name ?? 'Supplier';

  /// What the goods that came cost: null when a line has no price.
  String? costOf(Map<String, int> came) {
    var all = 0;
    for (final line in lines) {
      final n = came[line.id] ?? line.count;
      final one = pesewasOf(line.cost);
      if (n > 0 && one == null) return null;
      all += n * (one ?? 0);
    }
    return fromPesewas(all);
  }

  /// A receive confirmation, including a recovery read, has to match the
  /// supplier and every line the member reviewed. The order may be reordered.
  bool confirmsReceipt(GoodsOrder reviewed, Map<String, int> expected) {
    if (id != reviewed.id ||
        state != OrderState.came ||
        supplier?.id != reviewed.supplier?.id ||
        lines.isEmpty ||
        lines.length != reviewed.lines.length) {
      return false;
    }
    final saved = {for (final l in lines) l.id: l};
    for (final before in reviewed.lines) {
      final after = saved.remove(before.id);
      if (after == null ||
          after.goodId != before.goodId ||
          after.count != before.count ||
          after.inPack != before.inPack ||
          after.cost != before.cost ||
          after.came != (expected[before.id] ?? before.count)) {
        return false;
      }
    }
    return saved.isEmpty;
  }

  static GoodsOrder? read(Json j) {
    final id = readText(j['id']);
    final status = switch (j['status']) {
      'RECEIVED' => OrderState.came,
      'CANCELLED' => OrderState.cancelled,
      'DRAFT' => OrderState.draft,
      'SUBMITTED' => OrderState.onTheWay,
      _ => null,
    };
    final items = j['items'];
    final rows = [...readList(items, OrderLine.read).nonNulls];
    if (id == null ||
        status == null ||
        items is! List ||
        rows.length != items.length ||
        rows.map((l) => l.id).toSet().length != rows.length) {
      return null;
    }
    return GoodsOrder(
      id: id,
      number: readText(j['poNumber']) ?? '—',
      state: status,
      lines: rows,
      supplier: Supplier.read(readMap(j['supplier'])),
      total: readCedis(j['totalCostGhs']),
      made: readTime(j['createdAt']),
      expected: DateTime.tryParse('${j['expectedDate']}')?.toUtc(),
      cameAt: readTime(j['receivedDate']),
      notes: readText(j['notes']),
    );
  }
}

/// One thing somebody wants to order.
@immutable
class Wanted {
  const Wanted({
    required this.goodId,
    required this.name,
    required this.count,
    required this.cost,
    this.inPack,
    this.picture,
  });

  final String goodId;
  final String name;
  final int count;
  final int? inPack;
  final String cost;
  final String? picture;

  int get pesewas => count * (pesewasOf(cost) ?? 0);

  Json get sent => {
    'productId': goodId,
    'productName': name,
    'quantity': count,
    'unitsPerPack': ?inPack,
    'unitCostGhs': cost,
  };
}

/// How a counted line stands against the shelf now.
enum LineState { same, moved, gone }

@immutable
class CountLine {
  const CountLine({
    required this.id,
    required this.name,
    required this.had,
    this.now,
    this.counted,
    this.picture,
    this.aside,
    this.state = LineState.same,
  });

  final String id;
  final String name;

  /// The figure it was counted against.
  final int had;

  /// What Azaman has at this moment.
  final int? now;
  final int? counted;
  final String? picture;

  /// Set aside for orders waiting to be handed over, already off [now].
  final int? aside;
  final LineState state;

  /// A count that still holds.
  bool get done => counted != null && state == LineState.same;

  /// Sold or received since: it has to be counted again.
  bool get again => counted != null && state == LineState.moved;

  int get off => counted == null ? 0 : counted! - had;

  static CountLine? read(Json j) {
    final id = readText(j['id']);
    if (id == null) return null;
    return CountLine(
      id: id,
      name: readText(j['name']) ?? '—',
      had: readInt(j['systemQty']) ?? 0,
      now: readInt(j['currentQty']),
      counted: readInt(j['countedQty']),
      picture: readText(j['photoUrl']),
      aside: readInt(j['reservedQty']),
      state: switch (j['stockState']) {
        'CHANGED' => LineState.moved,
        'MISSING' || 'NOT_TRACKED' => LineState.gone,
        _ => LineState.same,
      },
    );
  }
}

@immutable
class StockCount {
  const StockCount({
    required this.id,
    required this.number,
    required this.open,
    required this.lines,
    this.started,
    this.gone = const [],
  });

  final String id;
  final String number;
  final bool open;

  /// Lines counted before their good left the shop: their counts go too.
  final List<CountLine> gone;

  /// Without what is no longer sold or no longer counted.
  final List<CountLine> lines;
  final DateTime? started;

  int get counted => lines.where((l) => l.done).length;

  static StockCount? read(Json j) {
    final id = readText(j['id']);
    if (id == null) return null;
    final all = [...readList(j['items'], CountLine.read).nonNulls];
    return StockCount(
      id: id,
      number: readText(j['countNumber']) ?? '—',
      open: const {'OPEN', 'COUNTED'}.contains(j['status']),
      lines: [
        for (final l in all)
          if (l.state != LineState.gone) l,
      ],
      gone: [
        for (final l in all)
          if (l.state == LineState.gone && l.counted != null) l,
      ],
      started: readTime(j['createdAt']),
    );
  }
}

typedef LowGood = ({
  String id,
  String name,
  int? left,
  int? reserved,
  int? lowAt,
  String? picture,
});

/// Keep quantities from the complete ledger with the page they describe.
/// Never combine a refreshed order list with an earlier incoming balance.
class GoodsOrders extends UnmodifiableListView<GoodsOrder> {
  GoodsOrders._(super.source, this.incomingUnits, this.olderOpenCursor);

  final String? olderOpenCursor;

  final Map<String, int>? incomingUnits;

  factory GoodsOrders(
    List<GoodsOrder> orders,
    Object? totals, {
    Object? submitted,
    bool hasSubmitted = false,
    String? olderOpenCursor,
  }) {
    final draft = <String, int>{};
    final visible = <String, int>{};
    for (final order in orders) {
      if (!order.open) continue;
      for (final line in order.lines) {
        final id = line.goodId;
        if (id == null) continue;
        final units = line.units(line.count - (line.came ?? 0));
        final bucket = order.state == OrderState.draft ? draft : visible;
        bucket[id] = (bucket[id] ?? 0) + units;
      }
    }
    if (orders.length < 100 && olderOpenCursor == null) {
      return GoodsOrders._(orders, Map.unmodifiable(visible), null);
    }
    Map<String, int>? readTotals(Object? value) {
      if (value is! Map) return null;
      final result = <String, int>{};
      for (final entry in value.entries) {
        final id = entry.key, units = entry.value;
        if (id is! String ||
            id.isEmpty ||
            id.trim() != id ||
            units is! int ||
            units < 0 ||
            units > 9007199254740991) {
          return null;
        }
        result[id] = units;
      }
      return result;
    }

    final all = readTotals(totals);
    // Older servers included drafts in the only aggregate. A visible draft
    // proves that aggregate cannot be used as confirmed replenishment.
    final incoming = hasSubmitted
        ? readTotals(submitted)
        : (draft.isEmpty ? all : null);
    if (all == null ||
        incoming == null ||
        incoming.length != all.length ||
        all.entries.any(
          (e) =>
              !incoming.containsKey(e.key) ||
              incoming[e.key]! > e.value - (draft[e.key] ?? 0),
        ) ||
        draft.keys.any((id) => !all.containsKey(id)) ||
        visible.entries.any((e) => (incoming[e.key] ?? 0) < e.value)) {
      return GoodsOrders._(orders, null, olderOpenCursor);
    }
    return GoodsOrders._(orders, Map.unmodifiable(incoming), olderOpenCursor);
  }
}

/// Available units already exclude customer reservations.
({int? incoming, int? needed}) replenishment(LowGood good, GoodsOrders orders) {
  final totals = orders.incomingUnits;
  if (totals == null) return (incoming: null, needed: null);
  final incoming = totals[good.id] ?? 0;
  final available = good.left, threshold = good.lowAt;
  final gap = available == null || threshold == null
      ? null
      : threshold + 1 - available - incoming;
  return (incoming: incoming, needed: gap == null || gap > 0 ? gap : 0);
}

class StockApi extends BusinessApi {
  StockApi(super.client, super.businessId);

  static const _retail = '/business-os/retail';
  static const _suppliers = '$_retail/suppliers';
  static const _orders = '$_retail/purchase-orders';
  static const _counts = '$_retail/stock-counts';

  static T _sure<T>(T? read) =>
      read ?? (throw const FormatException('The server did not confirm this.'));

  static List<Object?> _rows(Json body, String name) => body[name] is List
      ? body[name] as List
      : throw const FormatException('The stock could not be read.');

  Future<List<LowGood>> low() async =>
      readList(
        _rows(await read('$_retail/low-stock'), 'items'),
        (j) => (
          id: _sure(readText(j['id'])),
          name: readText(j['name']) ?? '—',
          left: _quantity(j['stockQty']),
          reserved: _quantity(j['reservedQty']),
          lowAt: _quantity(j['lowStockThreshold']),
          picture: readTexts(j['imageUrls']).firstOrNull,
        ),
      )..sort((a, b) {
        final x = a.left, y = b.left;
        if (x == null || y == null) {
          return (x == null ? 1 : 0) - (y == null ? 1 : 0);
        }
        return x.compareTo(y);
      });

  Future<List<Supplier>> suppliers() async => [
    ...readList(
      _rows(await read(_suppliers), 'suppliers'),
      Supplier.read,
    ).nonNulls,
  ];

  Future<Supplier> addSupplier(String name, {String? phone}) async {
    final details = {'name': name, 'phone': ?phone};
    return _confirmedSupplier(await post(_suppliers, details), details);
  }

  Future<Supplier> putRight(String id, Json what) async {
    final reply = await patch('$_suppliers/${inPath(id)}', what);
    return _confirmedSupplier(reply, what, id: id);
  }

  Supplier _confirmedSupplier(Json reply, Json sent, {String? id}) {
    final row = readMap(reply['supplier']);
    final supplier = _sure(Supplier.read(row));
    if ((id != null && supplier.id != id) ||
        !sent.entries.every((entry) {
          final value = entry.value;
          final expected = value is String ? readText(value) : value;
          final actual = row[entry.key];
          return row.containsKey(entry.key) &&
              (actual is String ? readText(actual) : actual) == expected;
        })) {
      throw const FormatException('The server did not confirm this supplier.');
    }
    return supplier;
  }

  Future<void> removeSupplier(String id) => remove('$_suppliers/${inPath(id)}');

  Future<SupplierStatement> statement(
    String id, {
    SupplierStatement? previous,
  }) async {
    final cursor = previous?.nextCursor;
    if (previous != null && (cursor == null || previous.supplierId != id)) {
      throw SupplierStatement._invalid;
    }
    final suffix = cursor == null
        ? ''
        : '?cursor=${Uri.encodeQueryComponent(cursor)}';
    final body = await read('$_suppliers/${inPath(id)}/statement$suffix');
    if (body['success'] != true) throw SupplierStatement._invalid;
    return SupplierStatement.read(
      readMap(body['statement']),
      id,
      previous: previous,
    );
  }

  Future<void> recordSupplierEntry(
    String id, {
    required SupplierEntryKind kind,
    required int pesewas,
    required String reference,
    required SupplierStatement reviewed,
    required String requestId,
  }) async {
    if (reviewed.supplierId != id ||
        pesewas <= 0 ||
        pesewas > 999999999999 ||
        (kind == SupplierEntryKind.payment && pesewas > reviewed.outstanding) ||
        !SupplierStatement.validReference(reference)) {
      throw const FormatException('Check the amount and reference.');
    }
    final body = await post('$_suppliers/${inPath(id)}/statement', {
      'kind': kind.code,
      'amountGhs': fromPesewas(pesewas),
      'reference': reference,
      'requestId': requestId,
      // A new invoice and a payment can leave the same net balance.
      'expectedBilledGhs': fromPesewas(reviewed.billed),
      'expectedPaidGhs': fromPesewas(reviewed.paid),
      'expectedOutstandingGhs': fromPesewas(reviewed.outstanding),
    }, requestId);
    final row = readMap(body['entry']);
    final entry = SupplierStatement._entry(row, id);
    if (body['success'] != true ||
        row['supplierId'] != id ||
        row['requestId'] != requestId ||
        entry.kind != kind ||
        entry.pesewas != pesewas ||
        entry.reference != reference) {
      throw const FormatException('The server did not confirm this entry.');
    }
  }

  Future<GoodsOrders> orders({String? openBefore}) async {
    final response = await read(
      openBefore == null
          ? _orders
          : '$_orders?openBefore=${Uri.encodeQueryComponent(openBefore)}',
    );
    final raw = _rows(response, 'purchaseOrders');
    final orders = readList(raw, GoodsOrder.read).nonNulls.toList();
    final next = response['olderOpenCursor'];
    if (orders.length != raw.length ||
        orders.map((order) => order.id).toSet().length != raw.length ||
        (next != null &&
            (next is! String || next.trim().isEmpty || next == openBefore)) ||
        (openBefore != null &&
            (orders.length > 100 ||
                orders.any((order) => !order.open) ||
                (orders.isEmpty && next != null)))) {
      throw const FormatException('Check your incoming orders again.');
    }
    // Continuations describe open orders only. The original read owns the
    // ledger totals, which already include the orders on every older page.
    if (openBefore != null) return GoodsOrders._(orders, null, next as String?);
    return GoodsOrders(
      orders,
      response['incomingUnits'],
      olderOpenCursor: next as String?,
      submitted: response['submittedUnits'],
      hasSubmitted: response.containsKey('submittedUnits'),
    );
  }

  Future<GoodsOrder> order(
    String supplierId,
    List<Wanted> what, {
    DateTime? expected,
  }) async => _sure(
    GoodsOrder.read(
      readMap(
        (await post(_orders, {
          'supplierId': supplierId,
          'items': [for (final w in what) w.sent],
          // Noon, so it is the same day everywhere near Ghana.
          if (expected != null)
            'expectedDate': DateTime.utc(
              expected.year,
              expected.month,
              expected.day,
              12,
            ).toIso8601String(),
        }))['purchaseOrder'],
      ),
    ),
  );

  // A receipt with only totals cannot confirm which batch went to each
  // location. Require every supplied detail, including the size allocation.
  static bool _confirmedTrace(Object? expected, Object? saved) {
    if (expected is Map) {
      return saved is Map &&
          expected.length == saved.length &&
          expected.keys.every(
            (key) => _confirmedTrace(expected[key], saved[key]),
          );
    }
    if (expected is List) {
      if (saved is! List ||
          saved.length != expected.length ||
          saved.length > 100) {
        return false;
      }
      // Printed serials are confirmed in scan order, including case.
      if (expected.isNotEmpty && expected.first is String) {
        for (var i = 0; i < expected.length; i++) {
          if (expected[i] != saved[i]) return false;
        }
        return true;
      }
      // The server can return batch rows in a different order. Consume each
      // match once, so a repeated size cannot stand in for a missing size.
      final remaining = List<Object?>.of(saved);
      for (final row in expected) {
        final i = remaining.indexWhere((other) => _confirmedTrace(row, other));
        if (i < 0) return false;
        remaining.removeAt(i);
      }
      return true;
    }
    return expected is int
        ? saved is int && expected == saved
        : expected == saved;
  }

  Future<GoodsOrder> _close(String id, Json body) async {
    final reply = await patch('$_orders/${inPath(id)}', body);
    if (body.containsKey('receiptTrace') &&
        !_confirmedTrace(body['receiptTrace'], reply['receiptTrace'])) {
      if (readMap(
        body['receiptTrace'],
      ).values.any((row) => readMap(row).containsKey('serialNumbers'))) {
        throw const FormatException(
          'Serials were not confirmed. Check stock history before recording payment.',
        );
      }
      throw const FormatException(
        'Batch details were not confirmed. Check the order before recording payment.',
      );
    }
    final row = readMap(reply['purchaseOrder']);
    if (row['id'] != id ||
        row['status'] != body['status'] ||
        (row['businessProfileId'] != null &&
            row['businessProfileId'] != businessId)) {
      throw const FormatException('The server did not confirm this order.');
    }
    return _sure(GoodsOrder.read(row));
  }

  /// [came] by line, for those that came short; [sizes] by line.
  Future<GoodsOrder> receive(
    String id, {
    Map<String, int> came = const {},
    Map<String, Map<String, int>> sizes = const {},
    Json receiptTrace = const {},
  }) => _close(id, {
    'status': 'RECEIVED',
    if (receiptTrace.isNotEmpty) 'receiptTrace': receiptTrace,
    if (came.isNotEmpty) 'came': came,
    if (sizes.isNotEmpty) 'sizes': sizes,
  });

  Future<GoodsOrder> cancel(String id) => _close(id, {'status': 'CANCELLED'});

  Future<List<StockCount>> counts() async => [
    ...readList(
      _rows(await read(_counts), 'stockCounts'),
      StockCount.read,
    ).nonNulls,
  ];

  Future<StockCount> startCount() async =>
      _sure(StockCount.read(readMap((await post(_counts))['stockCount'])));

  /// [shown] is the figure the person saw while they counted.
  Future<void> count(
    String countId,
    String lineId,
    int counted, {
    required int shown,
    required int? previous,
  }) async {
    final item = readMap(
      (await patch('$_counts/${inPath(countId)}/items/${inPath(lineId)}', {
        'countedQty': counted,
        'systemQty': shown,
        'expectedCountedQty': previous,
      }))['item'],
    );
    if (item['id'] != lineId || _quantity(item['countedQty']) != counted) {
      _sure(null);
    }
  }

  static bool mayHaveReachedServer(Object error) =>
      error is! FormatException &&
      (error is! ApiException ||
          error.statusCode >= 500 ||
          error.statusCode == 408);

  // A dropped reconcile reply is not permission to submit twice. Require
  // the entire reviewed set, including skipped rows, on the same closed sheet.
  static bool matchesClosedSheet(StockCount review, Json row) {
    if (row['id'] != review.id ||
        row['status'] != 'RECONCILED' ||
        row['items'] is! List) {
      return false;
    }
    final remaining = {for (final line in review.lines) line.id: line};
    if (remaining.length != review.lines.length) return false;
    final seen = <String>{};
    for (final raw in row['items'] as List) {
      if (raw is! Map || !raw.containsKey('countedQty')) return false;
      final id = raw['id'];
      if (id is! String || id.isEmpty || !seen.add(id)) return false;
      final line = remaining.remove(id);
      if (line?.counted == null) {
        // Products no longer tracked may still have cleared rows.
        if (raw['countedQty'] != null) return false;
      } else if (_quantity(raw['countedQty']) != line!.counted ||
          _quantity(raw['systemQty']) != line.had) {
        return false;
      }
    }
    return remaining.isEmpty &&
        review.gone.every((line) => seen.contains(line.id));
  }

  /// Submit the figures on the review screen, including an empty count.
  Future<void> putInPlace(StockCount count) async {
    final at = '$_counts/${inPath(count.id)}';
    for (final line in count.gone) {
      final cleared = readMap(
        (await patch('$at/items/${inPath(line.id)}', {
          'countedQty': null,
          'expectedCountedQty': line.counted,
        }))['item'],
      );
      if (cleared['id'] != line.id ||
          !cleared.containsKey('countedQty') ||
          cleared['countedQty'] != null) {
        _sure(null);
      }
    }
    late final Json body;
    try {
      body = await post('$at/reconcile', {
        'expectedLines': [
          for (final line in count.lines)
            if (line.counted != null)
              {
                'id': line.id,
                'systemQty': line.had,
                'countedQty': line.counted,
              },
        ],
      });
    } catch (error) {
      if (!mayHaveReachedServer(error)) rethrow;
      try {
        final rows = _rows(await read(_counts), 'stockCounts');
        final matching = rows.whereType<Map>().where(
          (r) => r['id'] == count.id,
        );
        if (matching.length == 1 &&
            matchesClosedSheet(count, readMap(matching.single))) {
          return;
        }
      } catch (_) {
        // Keep the original failure when the recovery read also failed.
      }
      rethrow;
    }
    final saved = readMap(body['stockCount']);
    if (!matchesClosedSheet(count, saved)) {
      _sure(null);
    }
  }
}

final stockApiProvider = Provider.autoDispose.family<StockApi, String>(
  (ref, id) => StockApi(ref.watch(apiClientProvider), id),
);

final lowGoodsProvider = FutureProvider.autoDispose
    .family<List<LowGood>, String>(
      (ref, id) => ref.watch(stockApiProvider(id)).low(),
    );

final suppliersProvider = FutureProvider.autoDispose
    .family<List<Supplier>, String>((ref, id) {
      // A second worker may open the same business on a shared device.
      ref.watch(authProvider.select((a) => a.user?.id));
      return ref.watch(stockApiProvider(id)).suppliers();
    });

final supplierStatementProvider = FutureProvider.autoDispose
    .family<SupplierStatement, (String, String)>((ref, key) {
      ref.watch(authProvider.select((a) => a.user?.id));
      return ref.watch(stockApiProvider(key.$1)).statement(key.$2);
    });

final goodsOrdersProvider = FutureProvider.autoDispose
    .family<GoodsOrders, String>((ref, id) {
      ref.watch(authProvider.select((a) => a.user?.id));
      return ref.watch(stockApiProvider(id)).orders();
    });

final olderOpenOrdersProvider = FutureProvider.autoDispose
    .family<GoodsOrders, (String, String)>((ref, key) {
      ref.watch(authProvider.select((a) => a.user?.id));
      return ref.watch(stockApiProvider(key.$1)).orders(openBefore: key.$2);
    });

AutoDisposeFutureProvider<GoodsOrders> stockOrderPage(
  String businessId,
  String? before,
) => before == null
    ? goodsOrdersProvider(businessId)
    : olderOpenOrdersProvider((businessId, before));

final stockCountsProvider = FutureProvider.autoDispose
    .family<List<StockCount>, String>(
      (ref, id) => ref.watch(stockApiProvider(id)).counts(),
    );

/// Everything here that a delivery, an order or a count can change.
void readStockAgain(WidgetRef ref, String businessId) => ref
  ..invalidate(lowGoodsProvider(businessId))
  ..invalidate(goodsOrdersProvider(businessId))
  ..invalidate(stockCountsProvider(businessId));
