import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

typedef TransferJson = Map<String, dynamic>;
const _invalid = FormatException('Stock transfer could not be verified.');

String _text(Object? value) {
  if (value is! String || value.trim().isEmpty) throw _invalid;
  return value;
}

int _count(Object? value) {
  if (value is! int || value < 0) throw _invalid;
  return value;
}

List<String> transferSerialLines(String text) => text
    .split(RegExp(r'\r\n?|\n'))
    .map((s) => s.replaceAll(RegExp(r'^ +| +$'), ''))
    .where((s) => s.isNotEmpty)
    .toList();

String? transferSerialError(List<String> serials, int quantity) {
  if (quantity < 1 || quantity > 100 || serials.length != quantity) {
    return 'Enter one serial per unit, up to 100 units.';
  }
  final seen = <String>{};
  for (final serial in serials) {
    if (serial.isEmpty ||
        serial.length > 64 ||
        serial.startsWith(' ') ||
        serial.endsWith(' ') ||
        RegExp(r'[^\x20-\x7e]').hasMatch(serial)) {
      return 'Use 1 to 64 printable ASCII characters per serial.';
    }
    if (!seen.add(serial.toUpperCase())) {
      return 'A serial appears more than once.';
    }
  }
  return null;
}

class BranchStock {
  BranchStock._(
    this.id,
    this.name,
    this.sku,
    this.barcode,
    this.locationId,
    this.location,
    this.stock,
    this.group,
    this.sizes,
    this.serialsAllowed,
  );

  final String id, name, sku, barcode, locationId, location;
  final int stock;
  final String? group;
  final Map<String, int> sizes;

  final bool serialsAllowed;

  factory BranchStock.read(TransferJson row, {bool serialsAllowed = false}) {
    final sizes = <String, int>{};
    final variants = row['sizes'];
    final group = row['sizeGroup'];
    if (variants != null) {
      if (variants is! List || variants.isEmpty) throw _invalid;
      for (final size in variants) {
        if (size is! TransferJson) throw _invalid;
        final name = _text(size['name']);
        if (sizes.containsKey(name)) throw _invalid;
        sizes[name] = _count(size['left']);
      }
    }
    if ((group == null) != sizes.isEmpty) throw _invalid;
    return BranchStock._(
      _text(row['id']),
      _text(row['name']),
      _text(row['sku']),
      _text(row['barcode']),
      _text(row['locationId']),
      _text(row['locationLabel']),
      _count(row['stockQty']),
      group == null ? null : _text(group),
      Map.unmodifiable(sizes),
      serialsAllowed && sizes.isEmpty,
    );
  }

  bool matches(BranchStock other) =>
      other.id != id &&
      other.locationId != locationId &&
      other.sku != sku &&
      other.barcode == barcode &&
      other.group == group &&
      other.sizes.length == sizes.length &&
      sizes.keys.every(other.sizes.containsKey);

  int available(String? size) {
    if (size == null) return sizes.isEmpty ? stock : 0;
    final left = sizes[size] ?? 0;
    return left < stock ? left : stock;
  }
}

class BranchTransfer {
  BranchTransfer._(
    this.id,
    this.name,
    this.from,
    this.to,
    this.size,
    this.sent,
    this.received,
    this.returned,
    this.remaining,
    this.created,
    this.serialsRequired,
    this._identity,
  );

  final String id, name, from, to;
  final String? size;
  final int sent, received, returned, remaining;
  final DateTime created;
  final bool serialsRequired;
  final TransferJson _identity;

  String get fromId => _identity['fromLocationId'] as String;
  String get toId => _identity['toLocationId'] as String;
  String get fromSku => _identity['fromSku'] as String;
  String get toSku => _identity['toSku'] as String;
  String get fromProductId => _identity['fromProductId'] as String;
  String get toProductId => _identity['toProductId'] as String;
  String get barcode => _identity['barcode'] as String;
  String? get sizeGroup => _identity['sizeGroup'] as String?;

  String get state {
    if (remaining == 0) {
      if (received == sent) return 'Received';
      if (returned == sent) return 'Returned';
      return 'Received and returned';
    }
    if (received > 0 && returned > 0) return 'Partly received and returned';
    if (received > 0) return 'Partly received';
    if (returned > 0) return 'Partly returned';
    return 'In transit';
  }

  factory BranchTransfer.read(TransferJson row) {
    final sent = _count(row['quantity']);
    final received = _count(row['receivedQty']);
    final returned = _count(row['returnedQty']);
    final remaining = _count(row['remainingQty']);
    final created = DateTime.tryParse(_text(row['createdAt']));
    final updated = DateTime.tryParse(_text(row['updatedAt']));
    final requiredSerials = row['serialsRequired'];
    if ((requiredSerials != null && requiredSerials is! bool) ||
        (requiredSerials == true && (row['size'] != null || sent > 100)) ||
        sent == 0 ||
        sent > 1000000 ||
        received > sent ||
        returned > sent - received ||
        remaining != sent - received - returned ||
        created == null ||
        updated == null ||
        updated.isBefore(created) ||
        row['fromProductId'] == row['toProductId'] ||
        row['fromLocationId'] == row['toLocationId'] ||
        row['fromSku'] == row['toSku'] ||
        (row['sizeGroup'] == null) != (row['size'] == null)) {
      throw _invalid;
    }
    final identity = <String, dynamic>{
      for (final field in const [
        'fromProductId',
        'toProductId',
        'fromSku',
        'toSku',
        'barcode',
        'fromLocationId',
        'toLocationId',
      ])
        field: _text(row[field]),
      for (final field in const ['sizeGroup', 'size'])
        field: row[field] == null ? null : _text(row[field]),
    };
    return BranchTransfer._(
      _text(row['id']),
      _text(row['productName']),
      _text(row['fromLabel']),
      _text(row['toLabel']),
      identity['size'] as String?,
      sent,
      received,
      returned,
      remaining,
      created.toLocal(),
      requiredSerials == true,
      identity,
    );
  }
}

typedef TransferBoard = ({
  List<BranchStock> products,
  List<BranchTransfer> transfers,
});

enum TransferAction {
  dispatch('Dispatch'),
  receive('Receive'),
  sendBack('Return');

  const TransferAction(this.label);
  final String label;
}

/// Freeze the exact reviewed action. A lost reply is retried with the same
/// body and request id, even if the server already applied it.
class TransferOrder {
  TransferOrder._(
    this.action,
    this.quantity,
    this.title,
    this.route,
    this._identity,
    this.prior, {
    String? requestId,
    List<String> serialNumbers = const [],
  }) : serialNumbers = List.unmodifiable(serialNumbers),
       requestId = requestId ?? const Uuid().v4() {
    if ((prior != null && prior!.serialsRequired != serialNumbers.isNotEmpty) ||
        (serialNumbers.isNotEmpty &&
            (_identity['size'] != null ||
                transferSerialError(serialNumbers, quantity) != null))) {
      throw _invalid;
    }
  }

  final List<String> serialNumbers;

  final TransferAction action;
  final int quantity;
  final String title, route;
  final TransferJson _identity;
  final BranchTransfer? prior;
  final String requestId;

  factory TransferOrder.dispatch(
    BranchStock source,
    BranchStock destination, {
    required int quantity,
    String? size,
    List<String> serialNumbers = const [],
  }) {
    if (!source.matches(destination) ||
        quantity <= 0 ||
        quantity > 1000000 ||
        quantity > source.available(size)) {
      throw _invalid;
    }
    return TransferOrder._dispatch(
      source,
      destination,
      quantity,
      size,
      serialNumbers: serialNumbers,
    );
  }

  factory TransferOrder._dispatch(
    BranchStock source,
    BranchStock destination,
    int quantity,
    String? size, {
    String? requestId,
    List<String> serialNumbers = const [],
  }) {
    if (serialNumbers.isNotEmpty &&
        (!source.serialsAllowed || !destination.serialsAllowed)) {
      throw _invalid;
    }
    return TransferOrder._(
      TransferAction.dispatch,
      quantity,
      [source.name, ?size].join(' · '),
      '${source.location} (${source.sku}) → ${destination.location} (${destination.sku})',
      {
        'fromProductId': source.id,
        'toProductId': destination.id,
        'fromLocationId': source.locationId,
        'toLocationId': destination.locationId,
        'fromSku': source.sku,
        'toSku': destination.sku,
        'barcode': source.barcode,
        'size': size,
        'sizeGroup': source.group,
      },
      null,
      requestId: requestId,
      serialNumbers: serialNumbers,
    );
  }

  factory TransferOrder.action(
    BranchTransfer transfer,
    TransferAction action,
    int quantity, {
    List<String> serialNumbers = const [],
  }) {
    if (action == TransferAction.dispatch ||
        quantity < 1 ||
        quantity > transfer.remaining) {
      throw _invalid;
    }
    return TransferOrder._(
      action,
      quantity,
      [transfer.name, ?transfer.size].join(' · '),
      '${transfer.from} (${transfer.fromSku}) → ${transfer.to} (${transfer.toSku})',
      transfer._identity,
      transfer,
      serialNumbers: serialNumbers,
    );
  }

  TransferJson get body => {
    if (prior == null)
      ..._identity
    else ...{
      'kind': action == TransferAction.receive ? 'RECEIVE' : 'RETURN',
      'expectedRemaining': prior!.remaining,
    },
    'quantity': quantity,
    if (serialNumbers.isNotEmpty) 'serialNumbers': serialNumbers,
    'requestId': requestId,
  };

  // Keep the exact physical identifiers in the scoped secure journal until
  // the result is known. Derive labels, barcodes and SKUs from
  // a matching authorized board. A different product must never inherit an ID.
  TransferJson get recoveryRecord {
    final before = prior;
    return {
      'requestId': requestId,
      'action': action.name,
      'quantity': quantity,
      'from': _identity['fromProductId'],
      'to': _identity['toProductId'],
      'size': _identity['size'],
      if (serialNumbers.isNotEmpty) 'serials': jsonEncode(serialNumbers),
      'match': sha256
          .convert(
            utf8.encode(
              jsonEncode([
                requestId,
                action.name,
                quantity,
                _identity['fromProductId'],
                _identity['toProductId'],
                _identity['size'],
                before?.id,
                before?.sent,
                before?.received,
                before?.returned,
                _identity['fromSku'],
                _identity['toSku'],
                _identity['barcode'],
                _identity['fromLocationId'],
                _identity['toLocationId'],
                _identity['sizeGroup'],
                if (serialNumbers.isNotEmpty) serialNumbers,
              ]),
            ),
          )
          .toString(),
      if (before != null) ...{
        'transfer': before.id,
        'created': before.created.toUtc().toIso8601String(),
        'sent': before.sent,
        'received': before.received,
        'returned': before.returned,
      },
    };
  }

  static TransferOrder? restore(
    TransferJson record,
    TransferBoard board,
    String? branch,
  ) {
    final requestId = _text(record['requestId']);
    final action = TransferAction.values
        .where((value) => value.name == record['action'])
        .firstOrNull;
    final quantity = _count(record['quantity']);
    if (!RegExp(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
        ).hasMatch(requestId) ||
        action == null ||
        quantity == 0 ||
        quantity > 1000000) {
      throw _invalid;
    }
    final numbers = <String>[];
    if (record.containsKey('serials')) {
      final saved = jsonDecode(_text(record['serials']));
      if (saved is! List || saved.any((s) => s is! String)) throw _invalid;
      numbers.addAll(saved.cast<String>());
      if (transferSerialError(numbers, quantity) != null) throw _invalid;
    }
    final TransferOrder order;
    if (action == TransferAction.dispatch) {
      BranchStock? product(String key) =>
          board.products.where((p) => p.id == record[key]).firstOrNull;
      final from = product('from'), to = product('to');
      if (from == null ||
          to == null ||
          !from.matches(to) ||
          (numbers.isNotEmpty &&
              (!from.serialsAllowed || !to.serialsAllowed)) ||
          (branch != null && from.locationId != branch)) {
        return null;
      }
      // The first dispatch may have used up every unit.
      order = TransferOrder._dispatch(
        from,
        to,
        quantity,
        record['size'] as String?,
        requestId: requestId,
        serialNumbers: numbers,
      );
    } else {
      final row = board.transfers
          .where((t) => t.id == record['transfer'])
          .firstOrNull;
      if (row == null ||
          row.serialsRequired != numbers.isNotEmpty ||
          (branch != null &&
              branch !=
                  (action == TransferAction.receive ? row.toId : row.fromId))) {
        return null;
      }
      final received = _count(record['received']);
      final returned = _count(record['returned']);
      final remaining = row.sent - received - returned;
      if (received > row.received ||
          returned > row.returned ||
          quantity > remaining) {
        return null;
      }
      // A replay uses the original expectedRemaining even if a colleague
      // received more units before this phone came back online.
      final before = BranchTransfer._(
        row.id,
        row.name,
        row.from,
        row.to,
        row.size,
        row.sent,
        received,
        returned,
        remaining,
        row.created,
        row.serialsRequired,
        row._identity,
      );
      order = TransferOrder._(
        action,
        quantity,
        [row.name, ?row.size].join(' · '),
        '${row.from} (${row.fromSku}) → ${row.to} (${row.toSku})',
        row._identity,
        before,
        requestId: requestId,
        serialNumbers: numbers,
      );
    }
    final rebuilt = order.recoveryRecord;
    if (!order.visibleOn(board) ||
        rebuilt.length != record.length ||
        rebuilt.entries.any(
          (e) => !record.containsKey(e.key) || record[e.key] != e.value,
        )) {
      return null;
    }
    return order;
  }

  bool _matchesTransfer(BranchTransfer row) => _identity.entries.every(
    (entry) => row._identity[entry.key] == entry.value,
  );

  // Receiving and returning only move counts forward. Neither a refresh
  // nor a replay may substitute another shipment or undo a counted unit.
  bool _continues(BranchTransfer before, BranchTransfer row) =>
      row.id == before.id &&
      row.sent == before.sent &&
      row.created == before.created &&
      row.serialsRequired == before.serialsRequired &&
      row.received >= before.received &&
      row.returned >= before.returned &&
      _matchesTransfer(row);

  /// A worker can retain stock access while losing just one destination.
  /// The server filters the board to their current branches. Do not expose
  /// an earlier attempt unless this board still identifies both ends.
  bool visibleOn(TransferBoard board) {
    final before = prior;
    if (before != null) {
      return board.transfers.any((row) => _continues(before, row));
    }
    // A lost dispatch reply may already have reduced the shelf to zero.
    // Only identity matters for retrying the original request ID.
    bool matches(BranchStock product, String side) =>
        product.id == _identity['${side}ProductId'] &&
        product.locationId == _identity['${side}LocationId'] &&
        product.sku == _identity['${side}Sku'] &&
        product.barcode == _identity['barcode'] &&
        (serialNumbers.isEmpty || product.serialsAllowed) &&
        product.group == _identity['sizeGroup'] &&
        (product.group == null || product.sizes.containsKey(_identity['size']));
    return board.products.any((p) => matches(p, 'from')) &&
        board.products.any((p) => matches(p, 'to'));
  }

  bool confirms(BranchTransfer saved, bool replayed) {
    final before = prior;
    if (before == null) {
      return _matchesTransfer(saved) &&
          saved.serialsRequired == serialNumbers.isNotEmpty &&
          saved.sent == quantity &&
          (replayed || saved.remaining == quantity);
    }
    if (!_continues(before, saved)) return false;
    final received =
        before.received + (action == TransferAction.receive ? quantity : 0);
    final returned =
        before.returned + (action == TransferAction.sendBack ? quantity : 0);
    // A replay can already include a later, separate receipt.
    return replayed
        ? saved.received >= received && saved.returned >= returned
        : saved.received == received && saved.returned == returned;
  }
}

class StockTransferApi {
  StockTransferApi(this.client, this.store);
  final ApiClient client;
  final String store;
  static const path = '/business-os/retail/stock-transfers';

  TransferJson _read(List<int> bytes) {
    final body = jsonDecode(utf8.decode(bytes));
    if (body is! TransferJson ||
        body['success'] != true ||
        body['businessProfileId'] != store) {
      throw _invalid;
    }
    return body;
  }

  Future<TransferBoard> load() async {
    final response = await client.get(path, headers: workplaceHeaders(store));
    if (response.statusCode != 200) throw _invalid;
    final body = _read(response.bodyBytes);
    final products = body['products'], transfers = body['transfers'];
    if (products is! List || transfers is! List) throw _invalid;
    final allowed = body['serialsAllowed'] == true;
    final items = products
        .cast<TransferJson>()
        .map((row) => BranchStock.read(row, serialsAllowed: allowed))
        .toList();
    final history = transfers
        .cast<TransferJson>()
        .map(BranchTransfer.read)
        .toList();
    if (items.map((p) => p.id).toSet().length != items.length ||
        history.map((t) => t.id).toSet().length != history.length) {
      throw _invalid;
    }
    return (products: items, transfers: history);
  }

  Future<BranchTransfer> submit(TransferOrder order) async {
    final prior = order.prior;
    final response = await client.post(
      prior == null ? path : '$path/${Uri.encodeComponent(prior.id)}/actions',
      order.body,
      headers: workplaceHeaders(store),
      idempotencyKey: order.requestId,
    );
    if (response.statusCode != 200) {
      throw ApiException(
        statusCode: response.statusCode,
        message: 'Transfer not confirmed.',
      );
    }
    final body = _read(response.bodyBytes);
    final row = body['transfer'], replayed = body['replayed'];
    if (row is! TransferJson ||
        replayed is! bool ||
        body['requestId'] != order.requestId) {
      throw _invalid;
    }
    final saved = BranchTransfer.read(row);
    if (!order.confirms(saved, replayed)) throw _invalid;
    return saved;
  }
}
