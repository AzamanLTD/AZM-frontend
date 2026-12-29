import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/models/room_bill_models.dart';

int? deskCashPesewas(String? text) {
  if (text == null ||
      !RegExp(r'^\d{1,9}(?:\.\d{1,2})?$').hasMatch(text.trim())) {
    return null;
  }
  return pesewasOf(readCedis(text));
}

/// A manual room charge, priced per unit. No rounding or silent truncation
/// between what the desk reviews and what the server receives.
class DeskExtra {
  const DeskExtra._(this.name, this.unit, this.quantity);
  final String name;
  final int unit;
  final int quantity;
  String get unitGhs => fromPesewas(unit);
  String get totalGhs => fromPesewas(unit * quantity);

  static DeskExtra? parse(String label, String price, String count) {
    final name = label.trim();
    final unit = deskCashPesewas(price);
    if (name.isEmpty ||
        name.length > 200 ||
        name.contains(RegExp(r'[\x00-\x1f]')) ||
        unit == null ||
        unit <= 0 ||
        !RegExp(r'^[1-9]\d?$').hasMatch(count.trim())) {
      return null;
    }
    return DeskExtra._(name, unit, int.parse(count.trim()));
  }

  Json get body => {'name': name, 'priceGhs': unitGhs, 'quantity': quantity};

  bool matches(Json line) =>
      line['postedByHotel'] == true &&
      line['orderedBy'] == null &&
      line['name'] == name &&
      line['quantity'] == quantity &&
      line['unitPriceGhs'] == unitGhs &&
      line['lineTotalGhs'] == totalGhs;
}

/// The desk can see a closed bill without a corresponding cash entry.
/// Keep the payment and reconciliation separate from the item totals.
class DeskCashRecord {
  DeskCashRecord._(
    this.match,
    this.id,
    this.paidAt,
    this.amount,
    this.received,
    this.change,
  );

  final String match;
  final String? id;
  final DateTime? paidAt;
  final String? amount, received, change;

  factory DeskCashRecord.read(Json row, String? total) {
    final amount = readCedis(row['amountGhs']);
    final received = readCedis(row['receivedGhs']);
    final change = readCedis(row['changeGhs']);
    final id = readText(row['receiptId']);
    final paidAt = readTime(row['paidAt']);
    final match = readText(row['match']) ?? 'UNKNOWN';
    if (row['currency'] != 'GHS' ||
        amount != total ||
        (match == 'MATCHED' &&
            (id == null || amount == null || paidAt == null)) ||
        (received == null) != (change == null) ||
        (received != null &&
            (amount == null ||
                pesewasOf(received)! - pesewasOf(change)! !=
                    pesewasOf(amount)))) {
      throw const FormatException('The cash record is inconsistent.');
    }
    return DeskCashRecord._(match, id, paidAt, amount, received, change);
  }

  String get description => switch (match) {
    'MATCHED' => 'Matches the income ledger.',
    'MISSING' => 'No matching income entry. Ask a manager to check.',
    'MISMATCH' =>
      'The ledger amount or currency differs. Ask a manager to check.',
    'DUPLICATE' => 'More than one income entry. Ask a manager to check.',
    'REVERSED' => 'The income entry was reversed. Ask a manager to check.',
    _ => 'The income entry could not be verified.',
  };
}

class DeskBill {
  DeskBill._(
    this.bill,
    this.tip,
    this.payment,
    this.mayTakeCash,
    this.mayOpen,
    this.mayPostExtra,
  );

  final RoomBill bill;
  final String? tip;
  final DeskCashRecord? payment;
  final bool mayTakeCash;
  final bool mayOpen;
  final bool mayPostExtra;

  factory DeskBill.read(Json body, String hotel, FrontDeskStay stay) {
    final row = readMap(body['data']);
    if (body['success'] != true ||
        row['reservationId'] != stay.id ||
        row['reservationStatus'] != 'CHECKED_IN' ||
        readMap(row['room'])['id'] != stay.room?.id ||
        ((row['reviewedCash'] == true ||
                row.containsKey('businessProfileId')) &&
            row['businessProfileId'] != hotel) ||
        row['items'] is! List ||
        !const {
          'NONE',
          'OPEN',
          'FINALIZED',
          'PAID',
          'CLOSED',
        }.contains(row['status'])) {
      throw const FormatException('The bill does not match this stay.');
    }
    final bill = RoomBill.fromJson(row);
    if (bill.settled != const {'PAID', 'CLOSED'}.contains(bill.status) ||
        (bill.status != 'NONE' && readText(bill.tabId) == null) ||
        (row['items'] as List).length != bill.lines.length) {
      throw const FormatException('Incomplete room bill.');
    }
    final totals = readMap(row['totals']);
    final total = deskCashPesewas(bill.total?.ghs);
    final tax = deskCashPesewas(readText(totals['taxTotalGhs']));
    final subtotal = deskCashPesewas(bill.subtotal?.ghs);
    // A stringified numeric ID or a repeated line cannot identify exactly
    // which charges the guest and the cashier reviewed.
    final identifiable =
        row['tabId'] is String &&
        readText(row['tabId']) == row['tabId'] &&
        (row['items'] as List).every(
          (item) =>
              item is Map &&
              item['id'] is String &&
              readText(item['id']) == item['id'] &&
              item['quantity'] is int,
        ) &&
        bill.lines.map((line) => line.id).toSet().length == bill.lines.length;
    final canSettle =
        row['reviewedCash'] == true &&
        identifiable &&
        stay.status == 'CHECKED_IN' &&
        readText(stay.room?.id) != null &&
        bill.enabled &&
        bill.status == 'OPEN' &&
        bill.lines.isNotEmpty &&
        total != null &&
        total > 0 &&
        subtotal != null &&
        tax != null &&
        subtotal + tax == total &&
        bill.lines.every(
          (l) => l.quantity > 0 && l.id.isNotEmpty && l.lineTotal != null,
        ) &&
        bill.lines.fold<int>(
              0,
              (sum, line) => sum + pesewasOf(line.lineTotal!.ghs)!,
            ) ==
            subtotal;
    final cash =
        bill.status == 'PAID' &&
            row['paymentMethod'] == 'CASH' &&
            row['cashRecord'] is Map
        ? DeskCashRecord.read(readMap(row['cashRecord']), bill.total?.ghs)
        : null;
    final mayOpen =
        bill.enabled &&
        bill.status == 'NONE' &&
        stay.room != null &&
        row['canOpenBill'] == true;
    final mayPost =
        row['reviewedCash'] == true &&
        row['reviewedCharges'] == true &&
        stay.status == 'CHECKED_IN' &&
        readText(stay.room?.id) != null &&
        bill.enabled &&
        bill.status == 'OPEN' &&
        identifiable &&
        (bill.lines.isEmpty || canSettle);
    return DeskBill._(
      bill,
      readCedis(totals['tipGhs']),
      cash,
      canSettle,
      mayOpen,
      mayPost,
    );
  }
}

extension DeskBilling on DeskApi {
  String _path(FrontDeskStay stay) =>
      '/business-os/hotel/stays/${inPath(stay.id)}';

  Future<DeskBill> roomBill(FrontDeskStay stay) async =>
      DeskBill.read(await read('${_path(stay)}/bill'), businessId!, stay);

  Future<DeskBill> openBill(FrontDeskStay stay) async {
    final body = await post('${_path(stay)}/open', {'roomId': stay.room!.id});
    final opened = DeskBill.read(body, businessId!, stay);
    if (!opened.bill.exists) throw const FormatException('Bill not confirmed.');
    return opened;
  }

  /// Use one key for this confirmation. The server checks the reviewed bill
  /// under lock, and every answer still needs a fresh read of the exact line.
  Future<DeskBill> postExtra(
    FrontDeskStay stay,
    DeskBill review,
    DeskExtra extra, {
    required String key,
    required bool Function() stillAllowed,
  }) async {
    if (!review.mayPostExtra || !stillAllowed()) {
      throw const FormatException('This bill cannot take charges.');
    }
    final current = await roomBill(stay);
    final previous = {for (final line in review.bill.lines) line.id};
    if (!current.mayPostExtra ||
        current.bill.tabId != review.bill.tabId ||
        current.bill.total?.ghs != review.bill.total?.ghs ||
        current.bill.lines.length != previous.length ||
        current.bill.lines.any((line) => !previous.contains(line.id)) ||
        !stillAllowed()) {
      throw const FormatException('The room bill or your access changed.');
    }
    final body = await post('${_path(stay)}/charges/reviewed', {
      ...extra.body,
      'expectedRoomId': stay.room!.id,
      'expectedTabId': review.bill.tabId,
      'expectedItemIds': previous.toList()..sort(),
      'expectedTotalGhs': review.bill.total?.ghs,
    }, key);
    final receipt = readMap(body['charge']);
    final itemId = receipt['itemId'];
    if (body['success'] != true ||
        receipt['reservationId'] != stay.id ||
        receipt['roomId'] != stay.room!.id ||
        receipt['tabId'] != review.bill.tabId ||
        itemId is! String ||
        itemId.isEmpty ||
        previous.contains(itemId) ||
        !stillAllowed()) {
      throw const FormatException('The charge was not confirmed.');
    }

    // Unlike the write response, the desk read includes the business id,
    // reviewed totals and cash record required for subsequent settlement.
    final fresh = await read('${_path(stay)}/bill');
    final checked = DeskBill.read(fresh, businessId!, stay);
    final rows = readList(readMap(fresh['data'])['items'], (row) => row);
    if (checked.bill.tabId != review.bill.tabId ||
        !checked.mayPostExtra ||
        !rows.any((line) => line['id'] == itemId && extra.matches(line)) ||
        !stillAllowed()) {
      throw const FormatException('The refreshed room bill did not match.');
    }
    return checked;
  }

  // A room move, a replacement bill, or a different service for the same
  // amount needs a fresh review. Item order is not part of the review.
  bool _sameCharges(DeskBill reviewed, DeskBill candidate) {
    final a = reviewed.bill;
    final b = candidate.bill;
    if (a.tabId != b.tabId ||
        a.subtotal?.ghs != b.subtotal?.ghs ||
        a.tax?.ghs != b.tax?.ghs ||
        a.total?.ghs != b.total?.ghs ||
        a.lines.length != b.lines.length) {
      return false;
    }
    final known = {for (final line in a.lines) line.id: line};
    for (final item in b.lines) {
      final line = known.remove(item.id);
      if (line == null ||
          line.name != item.name ||
          line.quantity != item.quantity ||
          line.lineTotal?.ghs != item.lineTotal?.ghs ||
          line.postedByHotel != item.postedByHotel ||
          line.orderedBy?.id != item.orderedBy?.id) {
        return false;
      }
    }
    return known.isEmpty;
  }

  Future<DeskBill> recordCash(
    FrontDeskStay stay,
    DeskBill review,
    int cash,
    String key, {
    required bool Function() stillAllowed,
  }) async {
    final expected = review.bill.total?.ghs;
    if (!review.mayTakeCash ||
        !stillAllowed() ||
        cash < pesewasOf(expected)! ||
        cash >= 100000000000) {
      throw const FormatException('Review the amount received.');
    }
    final current = await roomBill(stay);
    if (!stillAllowed() ||
        !current.mayTakeCash ||
        !_sameCharges(review, current)) {
      throw const FormatException('The room bill or your access changed.');
    }
    final body = await post('${_path(stay)}/settle-cash', {
      'expectedRoomId': stay.room!.id,
      'expectedTabId': review.bill.tabId,
      'expectedItemIds': review.bill.lines.map((line) => line.id).toList()
        ..sort(),
      'expectedTotalGhs': expected,
      'cashReceived': fromPesewas(cash),
      'idempotencyKey': key,
    }, key);
    // Only the staff receipt is authoritative. Guest bill views and legacy
    // replies omit the hotel reference or the reviewed ledger information.
    final receipt = readMap(body['data']);
    if (receipt['reviewedCash'] != true ||
        receipt['businessProfileId'] != businessId) {
      throw const FormatException('This is not a reviewed hotel receipt.');
    }
    final saved = DeskBill.read(body, businessId!, stay);
    if (!stillAllowed() ||
        !_sameCharges(review, saved) ||
        saved.payment?.match != 'MATCHED' ||
        saved.payment?.amount != expected ||
        saved.payment?.received != fromPesewas(cash)) {
      throw const FormatException('The cash receipt did not match.');
    }
    return saved;
  }
}
