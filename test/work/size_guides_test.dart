import 'package:azaman/work/shop/size_guides.dart';
import 'package:azaman/business_goods/goods_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'guides accept tenths of a centimetre and reject incomplete or reversed pairs',
    () {
      expect(
        chartFor('shoes', {'length.min': '24.1', 'length.max': '25'})!['mm'],
        {
          'length': [241, 250],
        },
      );
      for (final input in ['', '23', '24.12', '0', 'abc']) {
        expect(
          () => chartFor('shoes', {'length.min': '24', 'length.max': input}),
          throwsFormatException,
        );
      }
    },
  );
  test('flat and grouped size options retain charts and price adjustments', () {
    final chart = chartFor('shirts', {'chest.min': '96', 'chest.max': '101'});
    final row = {'name': 'Medium', 'priceDeltaGhs': '2.50', 'bodySize': chart};
    for (final input in [
      [row],
      [
        {
          'name': 'Size',
          'options': [row],
        },
      ],
    ]) {
      final group = ChoiceGroup.sizes(input).single;
      expect(group.sentAsSize['options'], [row]);
      expect(group.choices.single, isNot(const Choice('Medium', '2.50')));
    }
  });
  testWidgets(
    'a shop can preview and apply a range without a customer profile',
    (tester) async {
      Map<String, dynamic>? chart;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  final result = await Navigator.of(context)
                      .push<({Map<String, dynamic>? chart})>(
                        MaterialPageRoute(
                          builder: (_) => const SizeGuide(
                            name: 'Medium',
                            initial: null,
                            otherKinds: {'shirts'},
                          ),
                        ),
                      );
                  chart = result?.chart;
                },
                child: const Text('Guide'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Guide'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '96');
      await tester.enterText(find.byType(TextFormField).at(1), '101');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Apply to size'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('98.5 cm'), findsOneWidget);
      await tester.tap(find.text('Apply to size'));
      await tester.pumpAndSettle();
      expect(chart, {
        'kind': 'shirts',
        'mm': {
          'chest': [960, 1010],
        },
      });
    },
  );
}
