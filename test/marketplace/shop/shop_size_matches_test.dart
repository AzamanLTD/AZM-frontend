import 'package:azaman/marketplace/shop/shop_fit_notes.dart';
import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/models/business_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

BusinessProduct item({
  bool sold = false,
  String? countedGroup,
  bool? soldVariant,
  bool active = true,
  String kind = 'shirts',
  Map<String, List<int>>? mm,
}) => BusinessProduct.fromJson({
  'id': 'j',
  'businessProfileId': 'store',
  'name': 'Jacket',
  'isActive': active,
  'soldOut': sold,
  'stockState': sold ? 'SOLD_OUT' : 'IN_STOCK',
  if (soldVariant != null)
    'stockBySize': [
      {'name': 'M', 'soldOut': soldVariant},
    ],
  if (countedGroup != null) 'countedGroup': countedGroup,
  'variants': [
    {
      'name': 'M',
      'bodySize': {
        'kind': kind,
        'mm':
            mm ??
            {
              'chest': [900, 970],
              'arm': [590, 620],
            },
      },
    },
  ],
});
void main() {
  testWidgets(
    'Private matches require opt-in and compare stock with the last visit',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final sold = ValueNotifier(true);
      addTearDown(sold.dispose);
      final shop = BusinessProfile.fromJson({
        'id': 'store',
        'businessName': 'Studio',
      });
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ListView(
                  children: [
                    TextButton(
                      onPressed: () => showShopFitNotes(context),
                      child: const Text('Open'),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: sold,
                      builder: (_, out, child) => ShopSizeMatches(
                        key: ValueKey(out),
                        business: shop,
                        products: [
                          item(
                            sold: out,
                            mm: {
                              'chest': [900, 970],
                            },
                          ),
                        ],
                        onOpen: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await t.ensureVisible(find.text(label));
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('Open');
      await t.enterText(find.byType(TextField).first, '94');
      await tap('Save sizes');
      sold.value = false;
      await t.pumpAndSettle();
      expect(find.textContaining('Matches for my sizes'), findsNothing);
      sold.value = true;
      await tap('Open');
      await tap('Show matches in shops');
      await tap('Save sizes');
      await t.pumpAndSettle();
      expect(find.textContaining('Matches for my sizes'), findsNothing);
      sold.value = false;
      await t.pumpAndSettle();
      await tap('Matches for my sizes (1)');
      expect(find.textContaining('Product back in stock'), findsOneWidget);
    },
  );
  test(
    'A recommendation requires every merchant dimension and a listed product',
    () {
      const values = {'Bust or chest': 970, 'Arm length': 590};
      expect(sizeMatches(item(), values), ['M']);
      expect(sizeMatches(item(), {'Bust or chest': 970}), isEmpty);
      expect(sizeMatches(item(), {...values, 'Arm length': 589}), isEmpty);
      expect(sizeMatches(item(sold: true), values), isEmpty);
      expect(sizeMatches(item(active: false), values), isEmpty);
    },
  );
  test('a fit excludes only a known sold-out option in its own group', () {
    const values = {'Bust or chest': 970, 'Arm length': 590};
    expect(sizeMatches(item(soldVariant: true), values), isEmpty);
    expect(sizeMatches(item(soldVariant: false), values), ['M']);
    expect(
      sizeMatches(item(soldVariant: true, countedGroup: 'Colour'), values),
      ['M'],
    );
  });
  test(
    'Footwear compares the longer foot only when both lengths are known',
    () {
      final shoe = item(
        kind: 'shoes',
        mm: {
          'length': [250, 257],
        },
      );
      expect(sizeMatches(shoe, {'Left foot': 251}), isEmpty);
      expect(sizeMatches(shoe, {'Left foot': 251, 'Right foot': 258}), isEmpty);
      expect(sizeMatches(shoe, {'Left foot': 240, 'Right foot': 251}), ['M']);
    },
  );
  test('Unknown stock and size charts cannot establish a restock', () {
    expect(stockNotice(StockState.soldOut, StockState.untracked), isNull);
    expect(stockNotice(StockState.inStock, StockState.low), isNull);
    expect(
      stockNotice(StockState.soldOut, StockState.low),
      'Product back in stock',
    );
    expect(stockNotice(null, StockState.untracked), 'New to you');
  });
}
