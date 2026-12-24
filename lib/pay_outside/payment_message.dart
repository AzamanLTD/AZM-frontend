// lib/pay_outside/payment_message.dart
// =============================================================================
// Reads a mobile money message on the phone.
//
// A customer who paid a shop outside Azaman has a message from the network
// that says so. The message also says how much money is left in the wallet,
// which is nobody else's business. This file takes out only the parts a shop
// needs: how much was paid, to whom, when, and the transaction ID.
//
//  - The balance is cut out before anything else is read. Nothing here can
//    return it, and the message itself is never kept or sent.
//  - What the message does not say stays null. The screen shows "—" and lets
//    the customer type it. Nothing is guessed.
//  - Reading a message proves nothing. The shop still has to look at its own
//    account.
//
// The wording follows messages from MTN MoMo and Telecel Cash as seen in 2026.
// Other wordings fall back to looking for each part on its own.
// =============================================================================

enum MomoNetwork {
  mtn('MTN MoMo'),
  telecel('Telecel Cash'),
  at('AT Money');

  const MomoNetwork(this.label);
  final String label;
}

/// What a message is about. Only [sent] can show that a shop was paid.
enum PaymentMessageKind {
  /// Money left this wallet for somebody else.
  sent,

  /// Money came in, so it is not proof of paying.
  received,

  /// Cash taken from or given to an agent.
  cash,

  /// The payment did not go through, was turned back, or is still waiting.
  notDone,

  /// Parts of a payment were found, but not which way the money went.
  unclear,
}

class PaymentMessage {
  const PaymentMessage({
    required this.kind,
    this.amountPesewas,
    this.receiverName,
    this.receiverNumber,
    this.transactionId,
    this.paidAt,
    this.network,
  });

  final PaymentMessageKind kind;
  final int? amountPesewas;
  final String? receiverName;

  /// Ghana number with a leading zero, or the masked number as printed.
  final String? receiverNumber;
  final String? transactionId;

  /// Ghana keeps UTC all year, so the printed time is held as UTC.
  final DateTime? paidAt;
  final MomoNetwork? network;

  /// The exact amount as the server takes it: `1234.50`.
  String? get amount {
    final pesewas = amountPesewas;
    if (pesewas == null) return null;
    return '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';
  }

  bool get hasAnything =>
      amountPesewas != null ||
      transactionId != null ||
      receiverName != null ||
      receiverNumber != null;
}

/// Everything the message or picture says about payments, in the order it
/// says it. A picture of a message thread often holds more than one.
List<PaymentMessage> readPaymentMessages(String text) {
  final clean = _withoutBalance(_oneLine(text));
  if (clean.isEmpty) return const [];
  final starts = [for (final m in _messageStart.allMatches(clean)) m.start];
  final parts = <String>[];
  if (starts.isEmpty) {
    parts.add(clean);
  } else {
    for (var i = 0; i < starts.length; i++) {
      final end = i + 1 < starts.length ? starts[i + 1] : clean.length;
      parts.add(clean.substring(starts[i], end));
    }
  }
  return parts.map(_readOne).where((read) => read.hasAnything).toList();
}

/// The message that belongs to this bill: a payment that went out first, then
/// the right amount, then the right receiver, then the last one, which is the
/// newest in a thread.
PaymentMessage? messageForBill(
  List<PaymentMessage> messages, {
  required int expectedPesewas,
  String? receiverName,
  String? receiverNumber,
}) {
  PaymentMessage? best;
  var bestScore = -1;
  for (final message in messages) {
    var score = 0;
    if (message.kind == PaymentMessageKind.sent) score += 8;
    if (message.kind == PaymentMessageKind.unclear) score += 4;
    if (message.amountPesewas == expectedPesewas) score += 2;
    final agrees = receiverAgrees(
      message,
      name: receiverName,
      number: receiverNumber,
    );
    if (agrees == true) score += 1;
    if (score >= bestScore) {
      best = message;
      bestScore = score;
    }
  }
  return best;
}

/// Whether the message names the shop's own account. Null when the message or
/// the shop does not say enough to tell.
bool? receiverAgrees(PaymentMessage message, {String? name, String? number}) {
  final theirs = _lastNine(message.receiverNumber);
  final ours = _lastNine(number);
  if (theirs != null && ours != null) return theirs == ours;

  final printed = _nameWords(message.receiverName);
  final expected = _nameWords(name);
  if (printed.isEmpty || expected.isEmpty) return null;
  // Networks shorten names, so "K MENSAH" agrees with "KWAME MENSAH". At
  // least one whole word has to be the same.
  final printedIsShorter = printed.length <= expected.length;
  final small = printedIsShorter ? printed : expected;
  final big = [...(printedIsShorter ? expected : printed)];
  var whole = 0;
  for (final word in small) {
    var at = big.indexOf(word);
    if (at >= 0 && word.length > 1) whole++;
    if (at < 0) {
      at = big.indexWhere(
        (other) =>
            (word.length == 1 && other.startsWith(word)) ||
            (other.length == 1 && word.startsWith(other)),
      );
    }
    if (at < 0) return false;
    big.removeAt(at);
  }
  return whole > 0;
}

// ── Reading one message ──────────────────────────────────────────────────────

const _cedi = r'(?:GH[S¢₵C]|GH\s?[¢₵]|[¢₵])';
const _figure = r'\d[\dO,]*(?:\.[\dO]{1,2})?';

/// Where a new message begins.
final _messageStart = RegExp(
  r'(?:\b[\dO]{10,20}\s+Confirmed\b'
  r'|\bPayment\s+(?:made\s+|received\s+)?for\s+(?:GH|[¢₵])'
  r'|\bYour\s+payment\s+of\b'
  r'|\bCash[\s-]?(?:Out|In)\s+(?:made|received)\s+for\b'
  r'|\bMoney\s+Transfer\s+Deposit\s+received\b)',
  caseSensitive: false,
);

/// Any wording of "balance" with the money figure that follows it. A few other
/// words may stand between them ("balance after payment GHS 80.37").
final _balance = RegExp(
  r'(?:\b(?:your|new|current|available|wallet|account)\s+)*\bbal(?:ance)?\b\.?'
  '(?:[^.\\d]{0,30}?$_cedi\\s*-?\\s*$_figure|[\\s:=-]*$_figure)?',
  caseSensitive: false,
);

/// Money the network kept. It must never be read as the amount paid.
final _charges = RegExp(
  r'\b(?:fees?|tax(?:es)?|levy|charges?|charged)\b'
  r'(?:\s+(?:charged|charge|is|was|of)\b)*[\s:=-]*'
  '(?:$_cedi\\s*)?$_figure',
  caseSensitive: false,
);

final _money = RegExp('$_cedi\\s*($_figure)', caseSensitive: false);

String _oneLine(String text) => text
    .replaceAll(RegExp('[\u200B-\u200F\u202A-\u202E\u2066-\u2069]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The full stop keeps the words before the balance from running into the
/// words after it.
String _withoutBalance(String text) => text.replaceAll(_balance, ' . ');

PaymentMessage _readOne(String text) {
  final body = text.replaceAll(_charges, ' . ');
  final (name, number) = _receiver(body);
  return PaymentMessage(
    kind: _kind(body),
    amountPesewas: _amount(body),
    receiverName: name,
    receiverNumber: number,
    transactionId: _transactionId(body),
    paidAt: _time(body),
    network: _network(body),
  );
}

bool _has(String text, String pattern) =>
    RegExp(pattern, caseSensitive: false).hasMatch(text);

PaymentMessageKind _kind(String text) {
  if (_has(
    text,
    r'\b(?:failed|unsuccessful|not\s+successful|insufficient|declined'
    r'|cancell?ed|reversed|reversal|refunded|could\s+not\s+be|was\s+not'
    r'|pending|awaiting)\b',
  )) {
    return PaymentMessageKind.notDone;
  }
  if (_has(
    text,
    r'\bcash[\s-]?(?:out|in)\s+(?:made|received)\b|\bcashed\s+out\b'
    r'|\bwithdrawn\b|\bwithdrawal\b|\ba\s+deposit\s+of\b',
  )) {
    return PaymentMessageKind.cash;
  }
  if (_has(text, r'\breceived\s+(?:for\s+)?(?:GH|[¢₵])|\bcredited\b')) {
    return PaymentMessageKind.received;
  }
  if (_has(
    text,
    r'\bpayment\s+(?:made\s+)?for\s+(?:GH|[¢₵])|\byour\s+payment\s+of\b'
    r'|\bsent\s+to\b|\bpaid\s+to\b|\btransferred\s+to\b'
    r'|\byou\s+have\s+(?:sent|paid|transferred)\b|\bmoney\s+sent\b'
    r'|\bpayment\s+successful\b|\btransfer\s+successful\b',
  )) {
    return PaymentMessageKind.sent;
  }
  return PaymentMessageKind.unclear;
}

int? _amount(String text) {
  final found = _money.firstMatch(text)?.group(1);
  if (found == null) return null;
  final figure = found.toUpperCase().replaceAll('O', '0').replaceAll(',', '');
  final halves = figure.split('.');
  final cedis = int.tryParse(halves.first);
  if (cedis == null || cedis > 99999999) return null;
  final pesewas = halves.length < 2 ? 0 : int.parse(halves[1].padRight(2, '0'));
  final total = cedis * 100 + pesewas;
  return total == 0 ? null : total;
}

String? _transactionId(String text) {
  const labels = [
    r'\bFinancial\s+Transaction\s+ID\b',
    r'(?<!External )\bTransaction\s+(?:ID|No|Number)\b',
    r'\b(?:Trans|Txn|Tran)\.?\s*ID\b',
    r'\bTID\b',
  ];
  for (final label in labels) {
    final found = RegExp(
      '$label\\s*\\.?\\s*[:#=-]*\\s*([A-Z0-9][A-Z0-9.]{4,38}[A-Z0-9])',
      caseSensitive: false,
    ).firstMatch(text)?.group(1);
    final id = _cleanId(found);
    if (id != null) return id;
  }
  // Telecel puts it in front: "0000012345678901 Confirmed."
  return _cleanId(
    RegExp(
      r'\b([\dO]{10,20})\s+Confirmed\b',
      caseSensitive: false,
    ).firstMatch(text)?.group(1),
  );
}

String? _cleanId(String? raw) {
  if (raw == null || !raw.contains(RegExp(r'\d'))) return null;
  final upper = raw.toUpperCase();
  // Text read from a picture mixes up O and 0, and I, L and 1. Where the
  // rest is all figures, the odd letter is a figure too.
  final figures = upper.replaceAll('O', '0').replaceAll(RegExp('[IL]'), '1');
  final letters = RegExp('[A-Z]').allMatches(upper).length;
  if (RegExp(r'^\d+$').hasMatch(figures) && letters * 2 < upper.length) {
    return figures;
  }
  return upper;
}

const _clock =
    r'(?:\s*(?:at|,)?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([AP]M\b)?)';

DateTime? _time(String text) {
  // A day without a time would show as midnight, which nobody printed, so
  // both have to be there.
  final yearFirst = RegExp(
    '\\b(20\\d{2})[-/](\\d{1,2})[-/](\\d{1,2})$_clock',
    caseSensitive: false,
  ).firstMatch(text);
  if (yearFirst != null) return _date(yearFirst, year: 1, day: 3);
  final dayFirst = RegExp(
    '\\b(\\d{1,2})[-/](\\d{1,2})[-/](20\\d{2})$_clock',
    caseSensitive: false,
  ).firstMatch(text);
  return dayFirst == null ? null : _date(dayFirst, year: 3, day: 1);
}

DateTime? _date(RegExpMatch m, {required int year, required int day}) {
  final month = int.parse(m.group(2)!);
  final dayOfMonth = int.parse(m.group(day)!);
  var hour = int.parse(m.group(4)!);
  final minute = int.parse(m.group(5)!);
  final second = int.parse(m.group(6) ?? '0');
  final half = m.group(7)?.toUpperCase();
  if (half != null) {
    if (hour < 1 || hour > 12) return null;
    hour = hour % 12 + (half == 'PM' ? 12 : 0);
  }
  if (hour > 23 || minute > 59 || second > 59) return null;
  final when = DateTime.utc(
    int.parse(m.group(year)!),
    month,
    dayOfMonth,
    hour,
    minute,
    second,
  );
  // DateTime rolls 31 February over instead of refusing it.
  return when.month == month && when.day == dayOfMonth ? when : null;
}

MomoNetwork? _network(String text) {
  // Telecel names the other network in its messages, so it is asked first.
  if (_has(
    text,
    r'\b(?:telecel|vodafone)\s+cash\b|\b[\dO]{13,20}\s+confirmed\b',
  )) {
    return MomoNetwork.telecel;
  }
  if (_has(text, r'\bairtel\s*tigo\b|\bAT\s+money\b|\btigo\s+cash\b')) {
    return MomoNetwork.at;
  }
  if (_has(
    text,
    r'\bmtn\b|\bmomo\s+app\b|\bfinancial\s+transaction\s+id\b'
    r'|\bpayment\s+(?:made\s+)?for\s+GH',
  )) {
    return MomoNetwork.mtn;
  }
  return null;
}

/// Words that end a receiver's name.
const _nameEnd =
    r'(?=\s*(?:\.(?:\s|$)|,|\(|\)|\b(?:on|at|with|has\s+been|has|reference|ref'
    r'|token|transaction|trans|txn|financial|date|time|amount|network'
    r'|status)\b|$))';
const _toWhom = r'\b(?:to|recipient|receiver|merchant)\b\s*:?\s*';
const _phone = r'(\+?[\d*]{9,13})';

(String?, String?) _receiver(String text) {
  RegExpMatch? find(String pattern) =>
      RegExp(pattern, caseSensitive: false).firstMatch(text);

  String? name;
  String? number;

  // "sent to 0240000001 - KWAME BOATENG on MTN MOBILE MONEY"
  final numberFirst = find(
    '$_toWhom$_phone(?!\\d)\\s*[-–:,]?\\s*([A-Z][^\\d(]*?)?$_nameEnd',
  );
  if (numberFirst != null) {
    number = _number(numberFirst.group(1));
    name = _name(numberFirst.group(2));
  } else {
    name = _name(find('$_toWhom([A-Z0-9][^(]*?)$_nameEnd')?.group(1));
    // "to ADOM VENTURES 233240000001." or "to ADOM VENTURES (0240000001)"
    final behind = name == null
        ? null
        : RegExp('^(.*?)\\s+$_phone\$').firstMatch(name);
    if (behind != null) {
      name = _name(behind.group(1));
      number = _number(behind.group(2));
    } else {
      number = _number(
        find('$_toWhom[A-Z][^\\d(.]*?\\(\\s*$_phone\\s*\\)')?.group(1),
      );
    }
  }

  // MTN sends to other networks through a "PUSH" account and writes the real
  // receiver in the reference: "Reference: YAW MENSAH, 233500000001,1."
  if (name != null && _has(name, r'\bpush\b')) {
    final real = find(
      r'\bReference\s*:\s*([A-Z][^,\d]*?)\s*,\s*(\+?\d{9,13})\b',
    );
    if (real != null) {
      name = _name(real.group(1));
      number = _number(real.group(2));
    }
  }
  return (name, number);
}

String? _name(String? raw) {
  if (raw == null) return null;
  final name = raw.replaceAll(RegExp(r'^[\s.,:-]+|[\s.,:-]+$'), '');
  if (name.length < 2 || !name.contains(RegExp('[A-Za-z]'))) return null;
  return name.length > 80 ? name.substring(0, 80).trim() : name;
}

String? _number(String? raw) {
  if (raw == null) return null;
  final digits = raw.replaceAll('+', '');
  if (digits.contains('*')) return digits;
  if (digits.length == 12 && digits.startsWith('233')) {
    return '0${digits.substring(3)}';
  }
  if (digits.length == 10 && digits.startsWith('0')) return digits;
  return null;
}

String? _lastNine(String? number) {
  final digits = number?.replaceAll(RegExp(r'[\s+]'), '');
  if (digits == null || !RegExp(r'^\d{9,13}$').hasMatch(digits)) return null;
  return digits.substring(digits.length - 9);
}

const _smallWords = {
  'mr', 'mrs', 'ms', 'miss', 'dr', 'rev', 'the', 'and', 'of', //
  'ltd', 'limited', 'plc', 'llc', 'co', 'company', 'enterprise',
  'enterprises', 'ent', 'ventures', 'venture',
};

List<String> _nameWords(String? name) {
  if (name == null) return const [];
  final words = name
      .toLowerCase()
      .replaceAll(RegExp("['’]"), '')
      .split(RegExp('[^a-z0-9\u00c0-\u024f\u1e00-\u1eff]+'))
      .where((word) => word.isNotEmpty)
      .toList();
  final kept = words.where((word) => !_smallWords.contains(word)).toList();
  return kept.isEmpty ? words : kept;
}
