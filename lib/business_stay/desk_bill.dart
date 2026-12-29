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
  DeskBill._(this.bill, this.tip, this.payment, this.mayTakeCash, this.mayOpen);

  final RoomBill bill;
  final String? tip;
  final DeskCashRecord? payment;
  final bool mayTakeCash;
  final bool mayOpen;

  factory DeskBill.read(Json body, String hotel, FrontDeskStay stay) {
    final row = readMap(body['data']);
    if (body['success'] != true ||
        row['reservationId'] != stay.id ||
        row['reservationStatus'] != 'CHECKED_IN' ||
        readMap(row['room'])['id'] != stay.room?.id ||
        (row['reviewedCash'] == true && row['businessProfileId'] != hotel) ||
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
    final canSettle =
        row['reviewedCash'] == true &&
        stay.room != null &&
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
    return DeskBill._(
      bill,
      readCedis(totals['tipGhs']),
      cash,
      canSettle,
      mayOpen,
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

  Future<DeskBill> recordCash(
    FrontDeskStay stay,
    DeskBill review,
    int cash,
    String key,
  ) async {
    final expected = review.bill.total?.ghs;
    if (!review.mayTakeCash ||
        cash < pesewasOf(expected)! ||
        cash >= 100000000000) {
      throw const FormatException('Review the amount received.');
    }
    final body = await post('${_path(stay)}/settle-cash', {
      'expectedTotalGhs': expected,
      'cashReceived': fromPesewas(cash),
      'idempotencyKey': key,
    }, key);
    final saved = DeskBill.read(body, businessId!, stay);
    if (saved.bill.tabId != review.bill.tabId ||
        saved.payment?.amount != expected ||
        saved.payment?.received != fromPesewas(cash)) {
      throw const FormatException('The cash receipt did not match.');
    }
    return saved;
  }
}
