// WHICH PINS ARE TOO EASY TO GUESS: the rule, pinned.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/utils/pin_strength.dart';

void main() {
  test('four of the same digit is refused, with a reason', () {
    for (final pin in ['0000', '1111', '9999']) {
      expect(weakPinReason(pin), isNotNull, reason: pin);
    }
    expect(weakPinReason('0000'), contains('same digit'));
  });

  test('runs up or down are refused', () {
    for (final pin in ['1234', '0123', '6789', '4321', '3210', '9876']) {
      expect(weakPinReason(pin), contains('run'), reason: pin);
    }
  });

  test('a repeated pair is refused', () {
    for (final pin in ['1212', '2525', '0909']) {
      expect(weakPinReason(pin), contains('pair'), reason: pin);
    }
  });

  test('a run over nine and nought is a run, as on the keys', () {
    for (final pin in ['7890', '8901', '0987', '1098']) {
      expect(weakPinReason(pin), contains('run'), reason: pin);
    }
  });

  test('a PIN like a year is refused', () {
    for (final pin in ['1994', '2003', '1957']) {
      expect(weakPinReason(pin), contains('year'), reason: pin);
    }
  });

  test('ordinary PINs pass, and so does a run that is not a straight one', () {
    for (final pin in ['2580', '7391', '1357', '1235', '1243', '1123']) {
      expect(weakPinReason(pin), isNull, reason: pin);
    }
  });

  test('anything that is not four digits is not judged here', () {
    for (final pin in ['', '123', '12345', 'abcd', '12a4']) {
      expect(weakPinReason(pin), isNull, reason: pin);
    }
  });
}
