import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/models/business_models.dart';

/// A welcome or a restaurant with table QR codes needs explicit switches.
/// A missing answer cannot distinguish table-only service from an open menu.
final arrivalOptionsProvider = FutureProvider.autoDispose
    .family<ShopFulfilmentOptions, String>(
      (ref, id) => ref.watch(shopFulfilmentApiProvider).confirmedOptions(id),
    );

AutoDisposeFutureProvider<ShopFulfilmentOptions> eatOptionsFor(
  BusinessProfile business,
) => business.selfServiceDineIn
    ? arrivalOptionsProvider(business.id)
    : storeFulfilmentOptionsProvider(business.id);
