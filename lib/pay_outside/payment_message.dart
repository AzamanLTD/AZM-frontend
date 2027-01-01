// lib/pay_outside/payment_message.dart
// =============================================================================
// Reads a mobile money message on the phone.
//
// A customer who paid a shop outside Azaman has a message from the network
// that says so. The message also says how much money is left in the wallet,
// which is nobody else's business. This file takes out only the parts a shop
// needs: how much was paid, by whom and to whom, when, the reference and the
// transaction ID.
//
//  - A long message may need several pictures, often of another phone's
//    screen. They are joined where their words overlap, in any order.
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

/// The parts a shop looks for. [wire] is the server's name for each.
enum PaymentPart {
  amount('amount', 'the amount'),
  transactionId('transactionId', 'the transaction ID'),
  receiver('receiverName', 'who was paid'),
  reference('reference', 'the reference');

  const PaymentPart(this.wire, this.words);
  final String wire;
  final String words;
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
    this.transactionIdCut = false,
    this.reference,
    this.senderName,
    this.senderNumber,
    this.senderId,
    this.paidAt,
    this.network,
  });

  final PaymentMessageKind kind;
  final int? amountPesewas;
  final String? receiverName;

  /// Ghana number with a leading zero, or the masked number as printed.
  final String? receiverNumber;
  final String? transactionId;

  /// The picture ended in the middle of the transaction ID.
  final bool transactionIdCut;

  /// What the customer wrote on the payment. Empty when the message says they
  /// wrote nothing, null when no picture shows that part.
  final String? reference;

  /// Whoever the money came from, where the message names them.
  final String? senderName;
  final String? senderNumber;

  /// The name the text message came from, like `MobileMoney`.
  final String? senderId;

  /// Ghana keeps UTC all year, so the printed time is held as UTC.
  final DateTime? paidAt;
  final MomoNetwork? network;

  /// The exact amount as the server takes it: `1234.50`.
  String? get amount {
    final pesewas = amountPesewas;
    if (pesewas == null) return null;
    return '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';
  }

  /// What another picture might still show, in the order a person would look
  /// for it. Some messages never print a reference, so its absence alone does
  /// not mean that a part is missing.
  List<PaymentPart> get missing {
    final parts = [
      if (amountPesewas == null) PaymentPart.amount,
      if (transactionId == null || transactionIdCut) PaymentPart.transactionId,
      if (receiverName == null && receiverNumber == null) PaymentPart.receiver,
    ];
    if (parts.isNotEmpty && reference == null) parts.add(PaymentPart.reference);
    return parts;
  }

  bool get hasAnything =>
      amountPesewas != null ||
      transactionId != null ||
      receiverName != null ||
      receiverNumber != null;
}

/// The words of several pictures as one text. Two pictures of the same long
/// message share some words; they are laid over each other there. It does not
/// matter which was taken first. Pictures that share nothing follow each other
/// as they were chosen.
String joinPictures(List<String> pictures) {
  final waiting = [
    for (final picture in pictures)
      if (picture.trim().isNotEmpty) picture.trim().split(RegExp(r'\s+')),
  ];
  if (waiting.isEmpty) return '';
  // The name above the messages is known by standing on its own line, which
  // joining takes away, so it is put on one again.
  final senders = pictures.map(_senderId).nonNulls.toSet();
  final sender = senders.length == 1 ? senders.single : null;
  var joined = waiting.removeAt(0);
  while (waiting.isNotEmpty) {
    var best = (length: 0, first: 0, second: 0);
    var from = 0;
    for (var i = 0; i < waiting.length; i++) {
      final shared = _longestShared(joined, waiting[i]);
      if (shared.length > best.length) {
        best = shared;
        from = i;
      }
    }
    final next = waiting.removeAt(from);
    // Three words in a row are hardly ever the same by chance.
    if (best.length < 3) {
      joined = [...joined, ...next];
      continue;
    }
    // One picture has more before the shared words and one has more after
    // them. The other's few words there are the phone's own buttons.
    final a = joined, b = next;
    final head = best.first >= best.second
        ? a.sublist(0, best.first)
        : b.sublist(0, best.second);
    final afterA = a.sublist(best.first + best.length);
    final afterB = b.sublist(best.second + best.length);
    joined = [
      ...head,
      ...a.sublist(best.first, best.first + best.length),
      ...afterA.length >= afterB.length ? afterA : afterB,
    ];
  }
  final text = joined.join(' ');
  return sender == null ? text : '$sender\n$text';
}

({int length, int first, int second}) _longestShared(
  List<String> a,
  List<String> b,
) {
  String plain(String word) => word
      .toLowerCase()
      .replaceAll('o', '0')
      .replaceAll(RegExp('[il]'), '1')
      .replaceAll(RegExp('[^a-z0-9]'), '');
  final left = a.map(plain).toList(), right = b.map(plain).toList();
  var best = (length: 0, first: 0, second: 0);
  var row = List<int>.filled(right.length + 1, 0);
  for (var i = 0; i < left.length; i++) {
    final next = List<int>.filled(right.length + 1, 0);
    for (var j = 0; j < right.length; j++) {
      if (left[i] != right[j]) continue;
      final run = next[j + 1] = row[j] + 1;
      if (run > best.length) {
        best = (length: run, first: i - run + 1, second: j - run + 1);
      }
    }
    row = next;
  }
  return best;
}

/// Everything the message or picture says about payments, in the order it
/// says it. A picture of a message thread often holds more than one. A message
/// that is there twice comes back once.
List<PaymentMessage> readPaymentMessages(String text) {
  final header = _senderId(text);
  // A header like "From: AT-Money" names a service, never the customer.
  var body = text;
  if (header != null) {
    final lines = text.split(RegExp(r'[\r\n]+'));
    final index = lines.indexWhere((line) => _senderId(line) == header);
    if (index >= 0) lines.removeAt(index);
    body = lines.join(' ');
  }
  final clean = _withoutBalance(_oneLine(body));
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
  final read = <PaymentMessage>[];
  for (final part in parts) {
    // The first sender in a pasted thread cannot identify every transaction.
    final message = _readOne(part, parts.length == 1 ? header : null);
    if (!message.hasAnything) continue;
    final same = message.transactionId == null
        ? -1
        : read.indexWhere((m) => m.transactionId == message.transactionId);
    if (same < 0) {
      read.add(message);
    } else {
      read[same] = _together(read[same], message);
    }
  }
  return read;
}

/// Two messages about the same transaction. A later one that says it was
/// turned back counts for more than the one that said it went through.
PaymentMessage _together(PaymentMessage a, PaymentMessage b) => PaymentMessage(
  kind:
      a.kind == PaymentMessageKind.notDone ||
          b.kind == PaymentMessageKind.notDone
      ? PaymentMessageKind.notDone
      : a.kind == PaymentMessageKind.unclear
      ? b.kind
      : a.kind,
  amountPesewas: a.amountPesewas ?? b.amountPesewas,
  receiverName: a.receiverName ?? b.receiverName,
  receiverNumber: a.receiverNumber ?? b.receiverNumber,
  transactionId: a.transactionId,
  transactionIdCut: a.transactionIdCut && b.transactionIdCut,
  reference: (a.reference ?? '').isEmpty
      ? b.reference ?? a.reference
      : a.reference,
  senderName: a.senderName ?? b.senderName,
  senderNumber: a.senderNumber ?? b.senderNumber,
  senderId: a.senderId ?? b.senderId,
  paidAt: a.paidAt ?? b.paidAt,
  network: a.network != null && b.network != null && a.network != b.network
      ? null
      : a.network ?? b.network,
);

/// The message that belongs to this bill: a payment that went out first, then
/// the bill's own reference, then the right amount, then the right receiver,
/// then the last one, which is the newest in a thread.
PaymentMessage? messageForBill(
  List<PaymentMessage> messages, {
  required int? expectedPesewas,
  String? receiverName,
  String? receiverNumber,
  String? reference,
}) {
  PaymentMessage? best;
  var bestScore = -1;
  for (final message in messages) {
    var score = 0;
    if (message.kind == PaymentMessageKind.sent) score += 16;
    if (message.kind == PaymentMessageKind.unclear) score += 8;
    if (referenceAgrees(message, reference) == true) score += 4;
    if (expectedPesewas != null && message.amountPesewas == expectedPesewas) {
      score += 2;
    }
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

/// Whether the customer wrote this bill's reference on the payment. Null when
/// no picture shows it.
bool? referenceAgrees(PaymentMessage message, String? expected) {
  String plain(String text) => text
      .toUpperCase()
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1')
      .replaceAll(RegExp('[^A-Z0-9]'), '');
  final written = message.reference;
  if (written == null || expected == null) return null;
  final theirs = plain(written), ours = plain(expected);
  if (theirs.isEmpty || ours.isEmpty) return false;
  if (theirs.contains(ours)) return true;
  // On number keys people leave the letters out, and the date.
  final figures = RegExp(r'\d+$').firstMatch(ours)?.group(0) ?? '';
  final short = shortReference(expected) ?? figures;
  return short.length >= 8 && theirs.contains(short);
}

/// The end of a long bill number, which is enough to tell it by:
/// `AZM-20261224-481073922` is `481073922`. Null for a number without one.
String? shortReference(String reference) =>
    RegExp(r'^[A-Z]+-\d{8}-(\d{8,})$').firstMatch(reference)?.group(1);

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

PaymentMessage _readOne(String text, String? senderId) {
  final body = text.replaceAll(_charges, ' . ');
  final (name, number) = _receiver(body);
  final (from, fromNumber) = _sender(body);
  final id = _transactionId(body);
  return PaymentMessage(
    kind: _kind(body),
    amountPesewas: _amount(body),
    receiverName: name,
    receiverNumber: number,
    transactionId: id,
    transactionIdCut: id != null && _endsInside(body, id),
    reference: _reference(body),
    senderName: from,
    senderNumber: fromNumber,
    senderId: senderId,
    paidAt: _time(body),
    network: _network(body, senderId),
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
      '$label\\s*\\.?\\s*[:#=-]*\\s*([A-Z0-9][A-Z0-9.]{1,38}[A-Z0-9])',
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

/// A picture that stops in the middle of a transaction ID leaves a short
/// figure with nothing after it. The networks use ten figures and more.
bool _endsInside(String text, String id) =>
    RegExp(r'^\d+$').hasMatch(id) &&
    id.length < 9 &&
    RegExp(r'[A-Z0-9]$', caseSensitive: false).hasMatch(text.trim());

/// The words that open the next part of a message, so a reference without a
/// full stop does not run into it.
const _nextPart =
    r'(?=\s*(?:\.(?:\s|$)|$|\b(?:(?:financial\s+|external\s+)?trans(?:action)?'
    r'\.?\s*(?:id|no|fee)|txn|tid|fees?|tax|date|time|amount|status'
    r'|download|do\s+more|dial|thank|options|back|reply)\b))';

String? _reference(String text) {
  final found = RegExp(
    '\\b(?:payment\\s+)?(?:reference|ref|narration|note|message)\\b'
    '\\s*(?:no\\.?|number)?\\s*[:#=-]\\s*(.*?)$_nextPart',
    caseSensitive: false,
  ).firstMatch(text)?.group(1);
  if (found == null) return null;
  // "Reference: YAW MENSAH, 233500000001,1": MTN puts the receiver in front
  // of what the customer wrote when the money goes to another network.
  final pushed = RegExp(
    r'^[A-Z][^,\d]*,\s*\+?\d{9,13}\s*,\s*(.*)$',
    caseSensitive: false,
  ).firstMatch(found);
  final written = (pushed?.group(1) ?? found)
      .replaceAll(RegExp(r'^[\s.,:-]+|[\s.,:-]+$'), '')
      .trim();
  return written.length > 60 ? written.substring(0, 60).trim() : written;
}

/// Who paid, where the message says it: "from KOFI MENSAH", "Sender: ...".
(String?, String?) _sender(String text) {
  final found = RegExp(
    '\\b(?:from|sender(?:\\s+name)?)\\b\\s*:?\\s*$_phone?\\s*[-–:,]?\\s*'
    '([A-Z][^\\d(:]*?)?(?:\\s*\\(?\\s*$_phone\\s*\\)?)?$_nameEnd',
    caseSensitive: false,
  ).firstMatch(text);
  if (found == null) return (null, null);
  final name = _name(found.group(2));
  final number = _number(found.group(1) ?? found.group(3));
  // "from your wallet" and "from MTN MOBILE MONEY" name nobody.
  final nobody =
      name == null ||
      _has(
        name,
        r'^(?:your|my|the)\b|\b(?:mobile\s*money|momo|wallet|account|cash)\b',
      );
  return (nobody ? null : name, number);
}

/// The name above the messages. It stands on a line of its own, or after
/// "From:" on a phone with keys.
String? _senderId(String text) {
  const known =
      r'mobile\s?money|mtn\s?(?:momo|mobile\s?money)|momo|t-?cash'
      r'|(?:telecel|vodafone|vf|voda)[\s-]?cash|at[\s-]?money'
      r'|airtel\s?tigo(?:\s?money)?|g-?money';
  for (final line in text.split(RegExp(r'[\r\n]+')).take(12)) {
    // The merchant or the reference can itself be a network name.
    if (_messageStart.hasMatch(line) || _money.hasMatch(line)) break;
    final found = RegExp(
      '^[^A-Za-z0-9]*(?:(?:from|sender(?:\\s+id)?)\\s*:\\s*)?($known)'
      '[^A-Za-z0-9]*\$',
      caseSensitive: false,
    ).firstMatch(line.trim());
    if (found != null) return found.group(1);
    final labelled = RegExp(
      r'^(?:sender\s+id)\s*:\s*([A-Za-z0-9][\w .-]{1,18}\w)$',
      caseSensitive: false,
    ).firstMatch(line.trim());
    if (labelled != null) return labelled.group(1);
  }
  return null;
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

/// A hint for the review form only. Neither a pasted header nor the words
/// in a screenshot authenticate a payment. The recipient, destination network
/// and free-form reference are not evidence of the sender's network.
MomoNetwork? _network(String text, String? header) {
  final label = header?.toLowerCase().replaceAll(RegExp(r'[\s-]'), '');
  final sender = switch (label) {
    'mtnmomo' || 'mtnmobilemoney' => MomoNetwork.mtn,
    'telecelcash' ||
    'vodafonecash' ||
    'vfcash' ||
    'vodacash' ||
    'tcash' => MomoNetwork.telecel,
    'atmoney' || 'airteltigo' || 'airteltigomoney' => MomoNetwork.at,
    _ => null,
  };
  final clues = {
    ?sender,
    if (_has(
      text,
      r'^[\dO]{13,20}\s+confirmed\b|\byour\s+(?:telecel|vodafone)\s+cash\b',
    ))
      MomoNetwork.telecel,
    if (_has(
      text,
      r'\byour\s+(?:available\s+)?(?:airtel\s*tigo|AT\s+money|tigo\s+cash)\b',
    ))
      MomoNetwork.at,
    if (_has(
      text,
      r'\bfinancial\s+transaction\s+id\b|\bdownload\s+the\s+momo\s+app\b',
    ))
      MomoNetwork.mtn,
  };
  if (clues.isNotEmpty) return clues.length == 1 ? clues.single : null;
  // A common MTN wording is weaker than a named sender.
  if ((label == null || label == 'mobilemoney' || label == 'momo') &&
      _has(text, r'^payment\s+(?:made\s+)?for\s+GH')) {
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
