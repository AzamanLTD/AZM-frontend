// Pictures of the store cards with their full-size save buttons.
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/spoken_names_capture_test.dart --update-goldens
//
// writes PNGs to docs/screenshots/spoken_names/.

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/server_bookmarks_provider.dart';
import 'package:azaman/widgets/business_card.dart';
import 'package:azaman/widgets/marketplace/discovery/merchant_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_kit.dart';

BusinessProfile _store(String id, String name, String category) =>
    BusinessProfile.fromJson({
      'id': id,
      'bizId': 'BIZ-$id',
      'businessName': name,
      'category': category,
      'isVerified': true,
      'averageRating': 4.5,
      'products': [
        {
          'id': 'p-$id',
          'businessProfileId': id,
          'name': 'Item',
          'slug': 'item',
          'priceGhs': '49.50',
          'isActive': true,
        },
      ],
    });

void main() {
  for (final dark in [false, true]) {
    testWidgets('store cards, ${dark ? 'dark' : 'light'}', (tester) async {
      final a = _store('a', 'Corner Kitchen', 'FOOD_BEVERAGE');
      final b = _store('b', 'Market Lane Shop', 'RETAIL');
      await capturePage(
        tester,
        file: 'spoken_names/after/store_cards_${dark ? 'dark' : 'light'}.png',
        dark: dark,
        size: const Size(360, 900),
        overrides: [
          serverBookmarkIdsProvider.overrideWith((ref) => {'a'}),
        ],
        page: Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                BusinessCard(business: a, onTap: () {}),
                const SizedBox(height: 12),
                BusinessCard(business: b, onTap: () {}),
                const SizedBox(height: 12),
                Row(
                  children: [
                    SizedBox(
                      width: 164,
                      child: MerchantCard(business: a, onOpen: () {}),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 164,
                      child: MerchantCard(business: b, onOpen: () {}),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }, skip: !capturing);
  }
}
