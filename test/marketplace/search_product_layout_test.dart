import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/business_search_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/product_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoSearch extends Fake implements BusinessService {}

Widget _app(Widget home, double scale) => ProviderScope(
  overrides: [
    businessSearchProvider.overrideWith(
      (ref) => BusinessSearchNotifier(_NoSearch()),
    ),
  ],
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: home,
  ),
);

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'search fits long recent entries and category titles at ${scale}x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const query =
            'A long search for a very particular kind of local business close to my hotel';
        SharedPreferences.setMockInitialValues({
          'recent_biz_searches': [query],
        });
        await tester.pumpWidget(_app(const BusinessSearchScreen(), scale));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text(query), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Clear'));
        await tester.pump();
        await tester.pump();
        expect(find.text(query), findsNothing);
        final restaurant = find.text('Restaurants');
        await tester.ensureVisible(restaurant);
        await tester.pump();
        expect(restaurant.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    for (final featured in [false, true]) {
      testWidgets(
        'product action stays reachable with an offer and ETA at ${scale}x, featured $featured',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final product = BusinessProduct.fromJson({
            'id': 'bag',
            'name': 'Handmade woven leather travel bag with shoulder strap',
            'priceGhs': '85.00',
            'estimatedDelivery': 'Tomorrow afternoon',
            'offer': {
              'percentOff': '10',
              'minSpendGhs': '50.00',
              'firstOrderOnly': true,
            },
          });
          expect(product.offerNow, isNotNull);
          BusinessProduct? selected;
          await tester.pumpWidget(
            _app(
              Scaffold(
                body: Center(
                  child: SizedBox(
                    width: featured ? 160 : 138,
                    height: featured ? 280 : 138 / .62,
                    child: ProductCard(
                      product: product,
                      isHorizontal: featured,
                      onOrder: (item) => selected = item,
                    ),
                  ),
                ),
              ),
              scale,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          final button = find.byType(ElevatedButton);
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          final before = tester.getTopLeft(button);
          await tester.ensureVisible(find.text('Tomorrow afternoon'));
          await tester.pump();
          expect(tester.getTopLeft(button), before);
          expect(find.text('Tomorrow afternoon').hitTestable(), findsOneWidget);
          await tester.tap(button);
          await tester.pump();
          expect(selected, same(product));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
