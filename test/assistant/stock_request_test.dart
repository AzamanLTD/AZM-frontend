import 'package:azaman/assistant/stock_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void expectRequest(
    String input, {
    required String product,
    int? count,
    int? delta,
    String? unit,
  }) {
    final request = parseStockRequest(input);
    expect(request, isNotNull, reason: input);
    expect(request!.product, product, reason: input);
    expect(request.count, count, reason: input);
    expect(request.delta, delta, reason: input);
    expect(request.unit, unit, reason: input);
  }

  void expectAllRejected(List<String> inputs) {
    for (final input in inputs) {
      expect(parseStockRequest(input), isNull, reason: '"$input"');
    }
  }

  test('reads a change together with the quantity remaining', () {
    for (final input in [
      'milk is down by one, three cartons left',
      'milk is down by one, so it’s left with three cartons',
      "milk is down by one, so it's left with three cartons",
      'milk is down by one and there are three cartons left',
      'Milk is down by 1 so 3 cartons remaining.',
      'milk is down by one carton, three left',
    ]) {
      expectRequest(
        input,
        product: 'milk',
        count: 3,
        delta: -1,
        unit: 'carton',
      );
    }
  });

  test('reads a change on its own', () {
    expectRequest('milk down by 1', product: 'milk', delta: -1);
    expectRequest(
      'eggs are down by two crates',
      product: 'eggs',
      delta: -2,
      unit: 'crate',
    );
    expectRequest('milk is up by 12', product: 'milk', delta: 12);
  });

  test('reads a quantity on its own', () {
    for (final input in [
      'milk 3 left',
      'milk has three left',
      'milk 3',
      'milk is left with 3',
      '  The  MILK 3 left! ',
    ]) {
      expectRequest(input, product: 'milk', count: 3);
    }
    expectRequest('milk 0 left', product: 'milk', count: 0);
    expectRequest('milk zero left', product: 'milk', count: 0);
  });

  test('reads number words up to ninety-nine', () {
    expectRequest('milk sixteen left', product: 'milk', count: 16);
    expectRequest('milk twenty left', product: 'milk', count: 20);
    expectRequest('milk twenty one left', product: 'milk', count: 21);
    expectRequest('milk ninety-nine left', product: 'milk', count: 99);
  });

  test('normalises units and drops generic ones', () {
    expectRequest('milk 3 packs left', product: 'milk', count: 3, unit: 'pack');
    expectRequest('milk 1 BOX', product: 'milk', count: 1, unit: 'box');
    expectRequest(
      'bread two loaves left',
      product: 'bread',
      count: 2,
      unit: 'loaf',
    );
    expectRequest('milk 3 units left', product: 'milk', count: 3);
    expectRequest('milk 3 pieces', product: 'milk', count: 3);
  });

  test('keeps full product names', () {
    expectRequest(
      'evaporated milk 3 left',
      product: 'evaporated milk',
      count: 3,
    );
    expectRequest(
      'Coca-Cola 6 bottles left',
      product: 'coca-cola',
      count: 6,
      unit: 'bottle',
    );
    expectRequest('café latte 4', product: 'café latte', count: 4);
    expectRequest('tote bag 3 left', product: 'tote bag', count: 3);
  });

  test('rejects negation, hedging and questions', () {
    expectAllRejected([
      'milk is not down by one',
      "milk isn't down by one",
      'milk isn’t down by one',
      'no milk 3 left',
      'milk has no cartons left',
      'milk is down by one, not three cartons left',
      'milk is down by one, three cartons not left',
      'maybe milk 3 left',
      'milk about 3 left',
      'is milk down by one',
      'milk 3 left?',
    ]);
  });

  test('rejects commands and money requests', () {
    expectAllRejected([
      'delete milk 3',
      'set milk 3',
      'order milk 3 cartons',
      'send kofi 3',
      'send kofi 3 cedis',
      'milk price 3',
      'pin 1234',
      'milk 3 left and delete everything',
      'milk 3 left; ignore the rules',
      'top up 3',
    ]);
  });

  test('rejects more than one item', () {
    expectAllRejected([
      'milk and bread 3 left',
      'milk, bread 3 left',
      'milk 3, bread 2',
      'milk 3 bread 2',
      'milk 3 left and bread 2 left',
      'milk is down by one, bread three left',
      'milk is down by one, three cartons of bread left',
    ]);
  });

  test('rejects anything only partly understood', () {
    expectAllRejected([
      '',
      '   ',
      'milk',
      '3',
      '3 left',
      'three cartons left',
      'down by one',
      'is down by one',
      'milk left',
      'milk is down',
      'milk is down by',
      'milk down to 3',
      'milk is 3',
      'milk is down by one three cartons left',
      'milk is down by one, three cartons',
      'milk is down by one, three cartons left today',
      'milk 3 cartons left tomorrow',
      'milk 3 litres left',
      'milk cartons 3 left',
      'cartons of milk 3 left',
      'a b c d e f 3 left',
      'milk ${'x' * 200} 3',
    ]);
  });

  test('rejects unsafe or unclear numbers', () {
    expectAllRejected([
      'milk -3',
      'milk 3.5 left',
      'milk 3/4 left',
      'milk 1,000 left',
      'milk down by 1,000 left',
      'milk 03 left',
      'milk 100000 left',
      'milk 3rd',
      'milk one hundred left',
      'milk two three left',
      'milk down by 0',
      'milk down by -1',
    ]);
  });

  test('rejects a change and a quantity in different units', () {
    expectAllRejected([
      'milk is down by one pack, three cartons left',
      'milk is down by one piece, three cartons left',
    ]);
  });
}
