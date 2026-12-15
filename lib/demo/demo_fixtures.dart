// =============================================================================
// AZAMAN — DEMO FIXTURES: the model objects a few pushed screens are given.
//
// Built from the demo seed (the same data the demo server serves), so a screen
// opened from the jump list shows what it would show when opened by the screen
// that normally opens it.
// =============================================================================

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/rewards/rewards_models.dart';

abstract final class DemoFixtures {
  static BusinessProfile business(String bizId) => BusinessProfile.fromJson(
    Map<String, dynamic>.from(
      DemoMarketplaceSeed.getBusinessByBizId(bizId)['business'] as Map,
    ),
  );

  static List<BusinessProduct> products(String profileId) => [
    for (final p
        in (DemoMarketplaceSeed.getProducts(profileId)['products'] as List))
      BusinessProduct.fromJson(Map<String, dynamic>.from(p as Map)),
  ];

  static RetailProduct retailOf(BusinessProduct p) => RetailProduct(
    id: p.id,
    name: p.name,
    description: p.description,
    price: p.knownPriceUsdc,
    currency: p.knownPriceUsdc != null ? 'USDC' : null,
    priceUsdc: p.knownPriceUsdc,
    imageUrls: p.imageUrls,
    tags: p.tags,
    available: p.isActive,
  );

  static BusinessInvoice invoice() => BusinessInvoice.fromJson(
    Map<String, dynamic>.from(
      DemoMarketplaceSeed.getInvoice('inv-restaurant-001')['invoice'] as Map,
    ),
  );

  static DineInTab dineInTab() => DineInTab.fromJson(
    Map<String, dynamic>.from(
      (DemoMarketplaceSeed.getDineInTab('tab-demo-001')['data'] as Map),
    ),
  );

  static Voucher voucher() => Voucher.fromJson({
    'id': 'vch-1',
    'status': 'AVAILABLE',
    'businessProfileId': 'restaurant-001',
    'businessName': "Chef Abby's",
    'daysLeft': 20,
    'reward': {
      'type': 'PERCENT_OFF',
      'title': '10% off your order',
      'percentOff': '10',
    },
  })!;

  static PendingVouch vouch() => PendingVouch(
    id: 'pv-1',
    groupId: 'susu-1',
    groupName: 'Osu Savers',
    inviteeId: 2,
    inviteeUsername: 'Bella',
    relationship: 'Friend',
    reasonForTrust: 'We have saved together for two years.',
  );

  static Map<String, dynamic> trade() => {
    'id': 'trade-1',
    'status': 'COMPLETED',
    'amountUsdc': '50.00',
    'amountGhs': '771.00',
    'rate': '15.42',
    'paymentMethod': 'MTN MoMo',
    'createdAt': DateTime.now().toUtc().toIso8601String(),
  };
}
