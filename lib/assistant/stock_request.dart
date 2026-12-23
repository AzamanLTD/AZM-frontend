/// A stock statement about exactly one product, as understood from plain text.
///
/// This is only what the person said. The caller must still match [product]
/// to a real catalogue item and ask for confirmation before changing stock.
class StockRequest {
  const StockRequest({
    required this.product,
    this.count,
    this.delta,
    this.unit,
  });

  /// Lowercase product words, without a leading "the", "our" or "my".
  final String product;

  /// The stated quantity remaining, or null when none was stated.
  final int? count;

  /// The stated signed change (negative for "down"), or null when none was
  /// stated.
  final int? delta;

  /// Lowercase singular unit such as "carton". Null for bare numbers and for
  /// generic words such as "units" or "pieces".
  final String? unit;

  @override
  String toString() =>
      'StockRequest(product: $product, count: $count, delta: $delta, '
      'unit: $unit)';
}

/// Parses a stock statement, or returns null unless the whole input is
/// understood without ambiguity.
StockRequest? parseStockRequest(String input) {
  if (input.length > _maxInputLength) return null;
  // "1,000" and "1,3" must not be read as two separate numbers.
  if (_digitCommaDigit.hasMatch(input)) return null;

  final text = input
      .toLowerCase()
      .replaceAll(RegExp('[\u2018\u2019\u02bc]'), "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r' ?, ?'), ', ')
      .trim()
      .replaceFirst(RegExp(r' ?[.!]$'), '');

  final change = _changePattern.firstMatch(text);
  if (change != null) {
    final product = _validProduct(change.namedGroup('product')!);
    final amount = _number(change.namedGroup('amount')!);
    if (product == null || amount == null || amount == 0) return null;

    final countText =
        change.namedGroup('countLeft') ?? change.namedGroup('countWith');
    final amountUnit = change.namedGroup('amountUnit');
    final countUnit =
        change.namedGroup('unitLeft') ?? change.namedGroup('unitWith');
    // "Down by one pack, three cartons left" mixes two measures. One unit
    // cannot describe both numbers, so it is not safe to accept.
    if (amountUnit != null &&
        countUnit != null &&
        _units[amountUnit] != _units[countUnit]) {
      return null;
    }

    return StockRequest(
      product: product,
      count: countText == null ? null : _number(countText),
      delta: change.namedGroup('direction') == 'down' ? -amount : amount,
      unit: _units[countUnit ?? amountUnit],
    );
  }

  final level = _levelPattern.firstMatch(text);
  if (level == null) return null;
  final product = _validProduct(level.namedGroup('product')!);
  final count = _number(
    level.namedGroup('countLeft') ??
        level.namedGroup('countWith') ??
        level.namedGroup('countBare')!,
  );
  if (product == null || count == null) return null;
  return StockRequest(
    product: product,
    count: count,
    unit:
        _units[level.namedGroup('unitLeft') ??
            level.namedGroup('unitWith') ??
            level.namedGroup('unitBare')],
  );
}

const _maxInputLength = 160;
const _maxProductWords = 5;

final _digitCommaDigit = RegExp(r'\d\s*,\s*\d');

const _smallNumbers = <String, int>{
  'zero': 0,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
};

const _tens = <String, int>{
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
};

const _pluralUnits = <String, String>{
  'cartons': 'carton',
  'packs': 'pack',
  'packets': 'packet',
  'boxes': 'box',
  'crates': 'crate',
  'bottles': 'bottle',
  'cans': 'can',
  'tins': 'tin',
  'bags': 'bag',
  'sacks': 'sack',
  'sachets': 'sachet',
  'cases': 'case',
  'trays': 'tray',
  'jars': 'jar',
  'tubs': 'tub',
  'tubes': 'tube',
  'rolls': 'roll',
  'bars': 'bar',
  'bundles': 'bundle',
  'loaves': 'loaf',
  'pairs': 'pair',
  'buckets': 'bucket',
  'containers': 'container',
};

const _genericUnits = <String>{
  'unit',
  'units',
  'piece',
  'pieces',
  'pc',
  'pcs',
  'item',
  'items',
};

/// Every accepted unit word. Generic words map to null.
final _units = <String?, String?>{
  for (final entry in _pluralUnits.entries) ...{
    entry.key: entry.value,
    entry.value: entry.value,
  },
  for (final word in _genericUnits) word: null,
};

final _numberSource = () {
  final tens = _tens.keys.join('|');
  final ones = _smallNumbers.entries
      .where((entry) => entry.value >= 1 && entry.value <= 9)
      .map((entry) => entry.key)
      .join('|');
  final small = _smallNumbers.keys.join('|');
  return '(?:0|[1-9][0-9]{0,4}|(?:$tens)(?:[ -](?:$ones))?|$small)';
}();

final _unitSource = '(?:${_units.keys.join('|')})';

/// A number with an optional unit, captured under the given group names.
String _quantity(String number, String unit) =>
    '(?<$number>$_numberSource)(?: (?<$unit>$_unitSource))?';

const _productSource = '^(?:(?:the|our|my) )?(?<product>.+?)';

final _changePattern = RegExp(
  '$_productSource(?: (?:is|are))? (?<direction>down|up) by '
  '${_quantity('amount', 'amountUnit')}'
  '(?:'
  '(?:, (?:(?:so|and) )?| (?:so|and) )'
  '(?:'
  "(?:(?:it has|there are|there is|there's) )?"
  '${_quantity('countLeft', 'unitLeft')} (?:left|remaining)'
  '|'
  "(?:(?:it's|its|it is|now) )?left with "
  '${_quantity('countWith', 'unitWith')}'
  ')'
  ')?\$',
);

final _levelPattern = RegExp(
  '$_productSource(?:'
  '(?: (?:has|have))? '
  '${_quantity('countLeft', 'unitLeft')} (?:left|remaining)'
  '|'
  ' (?:is|are) left with ${_quantity('countWith', 'unitWith')}'
  '|'
  ' ${_quantity('countBare', 'unitBare')}'
  ')\$',
);

int? _number(String text) {
  final digits = int.tryParse(text);
  if (digits != null) return digits;
  final words = text.split(RegExp('[ -]'));
  if (words.length == 1) return _smallNumbers[text] ?? _tens[text];
  return _tens[words.first]! + _smallNumbers[words.last]!;
}

final _productWord = RegExp(r"^\p{L}+(?:['&-]\p{L}+)*$", unicode: true);

/// Words that show the text is not simply one product name: grammar left over
/// from a partly understood sentence, negation, hedging, or another request.
const _notProductWords = <String>{
  // Grammar, joining words and other items.
  'a', 'an', 'the', 'our', 'my', 'your', 'their', 'his', 'her', 'this',
  'that', 'these', 'those', 'i', 'we', 'you', 'he', 'she', 'they', 'it',
  "it's", 'its', 'me', 'us', 'them', 'and', 'or', 'plus', 'also', 'then',
  'so', 'but', 'with', 'of', 'to', 'by', 'from', 'for', 'at', 'in', 'on',
  'is', 'are', 'was', 'were', 'be', 'been', 'has', 'have', 'had', 'will',
  'would', 'should', 'could', 'if', 'when', 'there', "there's", 'now',
  'left', 'remaining', 'down', 'up', 'minus', 'stock', 'both', 'each',
  'all', 'every', 'everything', 'please', '&',
  // Negation.
  'no', 'not', 'none', 'never', 'nothing', 'neither', 'nor', 'without',
  'cannot', 'dont', 'isnt', 'arent', 'wasnt', 'hasnt', 'havent', 'doesnt',
  'didnt', 'wont', 'cant', 'aint', 'wrong', 'false', 'except',
  // Hedging, questions and unsupported quantities.
  'maybe', 'perhaps', 'about', 'around', 'almost', 'nearly', 'roughly',
  'approximately', 'over', 'under', 'only', 'what', 'which', 'who', 'why',
  'how', 'where', 'do', 'does', 'did', 'hundred', 'thousand', 'million',
  'dozen', 'dozens', 'half', 'quarter', 'couple', 'few', 'some', 'many',
  // Other requests, including anything about money or access.
  'add', 'set', 'make', 'change', 'update', 'edit', 'increase', 'decrease',
  'reduce', 'delete', 'remove', 'clear', 'reset', 'erase', 'drop', 'undo',
  'cancel', 'ignore', 'approve', 'confirm', 'order', 'reorder', 'buy',
  'sell', 'sold', 'pay', 'send', 'transfer', 'withdraw', 'deposit',
  'refund', 'charge', 'request', 'give', 'show', 'open', 'call', 'book',
  'price', 'cost', 'costs', 'discount', 'cedi', 'cedis', 'ghs', 'usdc',
  'money', 'cash', 'balance', 'wallet', 'pin', 'password', 'otp',
};

String? _validProduct(String product) {
  final words = product.split(' ');
  if (words.length > _maxProductWords) return null;
  for (final word in words) {
    if (!_productWord.hasMatch(word) ||
        word.endsWith("n't") ||
        _notProductWords.contains(word) ||
        _genericUnits.contains(word)) {
      return null;
    }
    // Covers hyphenated numbers such as "twenty-one" as well.
    if (word
        .split('-')
        .any(
          (part) => _smallNumbers.containsKey(part) || _tens.containsKey(part),
        )) {
      return null;
    }
  }
  // "Milk cartons 3" and "carton milk 3" hide a unit inside the name. A
  // trailing singular is kept, because "tote bag" is a real product name.
  if (words.length > 1 &&
      (_units.containsKey(words.first) ||
          words.any(_pluralUnits.containsKey))) {
    return null;
  }
  return product;
}
