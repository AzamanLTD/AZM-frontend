import 'package:azaman/screens/vault/vault_yield_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('compoundResultCopy', () {
    test('a positive figure is a credit with the amount', () {
      final r = compoundResultCopy(1.234);
      expect(r.credited, isTrue);
      expect(r.text, 'Compounded \$1.23!');
    });

    test('a decimal sent as text is read as the same figure', () {
      final r = compoundResultCopy('0.50');
      expect(r.credited, isTrue);
      expect(r.text, 'Compounded \$0.50!');
    });

    test('an explicit zero means nothing to compound yet', () {
      final r = compoundResultCopy(0);
      expect(r.credited, isFalse);
      expect(r.text, 'No yield to compound yet');
    });

    test('a missing figure is unknown, never "nothing to compound"', () {
      for (final raw in <Object?>[null, 'abc', double.nan, -2, <String>[]]) {
        final r = compoundResultCopy(raw);
        expect(r.credited, isFalse, reason: '$raw');
        expect(r.text, isNot(contains('No yield')), reason: '$raw');
        expect(r.text, isNot(contains('\$0')), reason: '$raw');
        expect(r.text, contains('went through'), reason: '$raw');
      }
    });
  });
}
