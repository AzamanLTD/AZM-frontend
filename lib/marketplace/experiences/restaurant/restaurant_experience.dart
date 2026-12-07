import 'package:azaman/marketplace/store_price.dart'
    show ChosenOptionPrice, cediPesewas, cediUnitPrice;

class RestaurantProductVariant {
  final String id;
  final String name;
  final double priceDelta;

  /// Stored cedi delta in pesewas (`priceDeltaGhs`), or null when none.
  final int? priceDeltaGhsPesewas;

  const RestaurantProductVariant({
    required this.id,
    required this.name,
    this.priceDelta = 0,
    this.priceDeltaGhsPesewas,
  });

  factory RestaurantProductVariant.fromJson(
    Map<String, dynamic> json,
    int index,
  ) {
    return RestaurantProductVariant(
      id: (json['id'] ?? json['value'] ?? json['label'] ?? 'variant-$index')
          .toString(),
      name: (json['name'] ?? json['label'] ?? json['value'] ?? 'Option')
          .toString(),
      priceDelta: json['priceDelta'] is num
          ? (json['priceDelta'] as num).toDouble()
          : double.tryParse('${json['priceDelta'] ?? 0}') ?? 0,
      priceDeltaGhsPesewas: cediPesewas(json['priceDeltaGhs']),
    );
  }
}

class RestaurantOptionGroup {
  final String id;
  final String name;
  final bool required;
  final int maxSelection;
  final List<RestaurantOption> options;

  const RestaurantOptionGroup({
    required this.id,
    required this.name,
    this.required = false,
    this.maxSelection = 1,
    this.options = const [],
  });

  factory RestaurantOptionGroup.fromJson(Map<String, dynamic> json, int index) {
    final rawOptions = json['options'];
    final rawMax = json['maxSelection'] ?? json['max'];
    final parsedMax = rawMax is num
        ? rawMax.toInt()
        : int.tryParse('${rawMax ?? 1}') ?? 1;
    return RestaurantOptionGroup(
      id: (json['id'] ?? json['groupId'] ?? 'modifier-$index').toString(),
      name: (json['name'] ?? 'Options').toString(),
      required: json['required'] == true,
      maxSelection: parsedMax < 1 ? 1 : parsedMax,
      options: rawOptions is List
          ? rawOptions
                .whereType<Map>()
                .toList(growable: false)
                .asMap()
                .entries
                .map(
                  (entry) => RestaurantOption.fromJson(
                    Map<String, dynamic>.from(entry.value),
                    entry.key,
                  ),
                )
                .toList(growable: false)
          : const [],
    );
  }
}

class RestaurantOption {
  final String id;
  final String name;
  final double priceDelta;

  /// Stored cedi delta in pesewas (`priceDeltaGhs`), or null when none.
  final int? priceDeltaGhsPesewas;

  const RestaurantOption({
    required this.id,
    required this.name,
    this.priceDelta = 0,
    this.priceDeltaGhsPesewas,
  });

  factory RestaurantOption.fromJson(Map<String, dynamic> json, int index) =>
      RestaurantOption(
        id: (json['id'] ?? json['value'] ?? json['name'] ?? 'option-$index')
            .toString(),
        name: (json['name'] ?? json['label'] ?? json['value'] ?? 'Option')
            .toString(),
        priceDelta: json['priceDelta'] is num
            ? (json['priceDelta'] as num).toDouble()
            : double.tryParse('${json['priceDelta'] ?? 0}') ?? 0,
        priceDeltaGhsPesewas: cediPesewas(json['priceDeltaGhs']),
      );
}

class RestaurantDish {
  final String id;
  final String name;
  final String? description;
  final double? price;
  final String? currency;
  final List<String> imageUrls;
  final List<RestaurantProductVariant> variants;
  final List<RestaurantOptionGroup> optionGroups;
  final String? locationId;
  final String? deliveryTerms;
  final String? estimatedDelivery;
  final int? preparationMins;
  final int? calorieCount;
  final bool available;

  const RestaurantDish({
    required this.id,
    required this.name,
    this.description,
    this.price,
    this.currency,
    this.imageUrls = const [],
    this.variants = const [],
    this.optionGroups = const [],
    this.locationId,
    this.deliveryTerms,
    this.estimatedDelivery,
    this.preparationMins,
    this.calorieCount,
    this.available = true,
  });

  factory RestaurantDish.fromJson(Map<String, dynamic> json) {
    final rawVariants = json['variants'];
    final rawGroups =
        json['modifierGroups'] ?? json['optionGroups'] ?? json['options'];

    final variants = <RestaurantProductVariant>[];
    if (rawVariants is List) {
      variants.addAll(
        rawVariants
            .whereType<Map>()
            .toList(growable: false)
            .asMap()
            .entries
            .map(
              (entry) => RestaurantProductVariant.fromJson(
                Map<String, dynamic>.from(entry.value),
                entry.key,
              ),
            ),
      );
    } else if (rawVariants is Map) {
      for (final entry in rawVariants.entries) {
        final values = entry.value;
        if (values is! List) continue;
        final options = values.whereType<Map>().toList(growable: false);
        for (var index = 0; index < options.length; index++) {
          final option = Map<String, dynamic>.from(options[index]);
          variants.add(
            RestaurantProductVariant(
              id: (option['id'] ?? option['value'] ?? '${entry.key}-$index')
                  .toString(),
              name: (option['name'] ?? option['label'] ?? option['value'] ?? '')
                  .toString(),
              priceDelta: option['priceDelta'] is num
                  ? (option['priceDelta'] as num).toDouble()
                  : double.tryParse('${option['priceDelta'] ?? 0}') ?? 0,
              priceDeltaGhsPesewas: cediPesewas(option['priceDeltaGhs']),
            ),
          );
        }
      }
    }

    final groups = <RestaurantOptionGroup>[];
    if (rawGroups is List) {
      groups.addAll(
        rawGroups
            .whereType<Map>()
            .toList(growable: false)
            .asMap()
            .entries
            .map(
              (entry) => RestaurantOptionGroup.fromJson(
                Map<String, dynamic>.from(entry.value),
                entry.key,
              ),
            ),
      );
    }

    return RestaurantDish(
      id: (json['id'] ?? json['dishId'] ?? '').toString(),
      name: (json['name'] ?? json['title'] ?? 'Dish').toString(),
      description: json['description']?.toString(),
      price: json['price'] is num
          ? (json['price'] as num).toDouble()
          : double.tryParse('${json['price'] ?? json['priceUsdc'] ?? ''}'),
      currency: json['currency']?.toString() ?? 'USDC',
      imageUrls: (json['imageUrls'] ?? json['images']) is List
          ? ((json['imageUrls'] ?? json['images']) as List)
                .map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
          : const [],
      variants: variants,
      optionGroups: groups,
      locationId: json['locationId']?.toString(),
      deliveryTerms: json['deliveryTerms']?.toString(),
      estimatedDelivery: json['estimatedDelivery']?.toString(),
      preparationMins: json['preparationMins'] == null
          ? null
          : int.tryParse('${json['preparationMins']}'),
      calorieCount: json['calorieCount'] == null
          ? null
          : int.tryParse('${json['calorieCount']}'),
      available: json['available'] != false && json['isAvailable'] != false,
    );
  }

  factory RestaurantDish.fromBusinessProductJson(Map<String, dynamic> json) =>
      RestaurantDish.fromJson(json);
}

class RestaurantTrayLine {
  final RestaurantDish dish;
  final int quantity;
  final Map<String, String> selections;

  const RestaurantTrayLine({
    required this.dish,
    this.quantity = 1,
    this.selections = const {},
  });

  String get key =>
      '${dish.id}:${selections.entries.map((e) => '${e.key}=${e.value}').join('|')}';

  RestaurantTrayLine copyWith({int? quantity}) => RestaurantTrayLine(
    dish: dish,
    quantity: quantity ?? this.quantity,
    selections: selections,
  );
}

class RestaurantTray {
  final List<RestaurantTrayLine> lines;
  const RestaurantTray({this.lines = const []});

  int get itemCount => lines.fold(0, (sum, line) => sum + line.quantity);

  RestaurantTray add(
    RestaurantDish dish, {
    Map<String, String> selections = const {},
  }) {
    final line = RestaurantTrayLine(
      dish: dish,
      selections: Map.unmodifiable(selections),
    );
    final index = lines.indexWhere((item) => item.key == line.key);
    if (index < 0) return RestaurantTray(lines: [...lines, line]);
    final updated = [...lines];
    updated[index] = updated[index].copyWith(
      quantity: updated[index].quantity + 1,
    );
    return RestaurantTray(lines: updated);
  }

  RestaurantTray setQuantity(String key, int quantity) {
    if (quantity <= 0)
      return RestaurantTray(
        lines: lines.where((line) => line.key != key).toList(growable: false),
      );
    return RestaurantTray(
      lines: lines
          .map(
            (line) =>
                line.key == key ? line.copyWith(quantity: quantity) : line,
          )
          .toList(growable: false),
    );
  }
}

/// Canonical TASK-013 effective unit price for one configured restaurant
/// dish build (name-based selections, as carried on the wire to the
/// backend):
///
/// - base resolves `RestaurantDish.price ?? fallbackPrice`
///   (`fallbackPrice` is the catalog `BusinessProduct.priceUsdc`);
/// - the selected size and option deltas are then applied.
///
/// Fail-closed: a non-finite or non-positive base — or a non-finite /
/// non-positive effective total — yields `null`, and callers must not
/// create a payable line or display a price for it. The detail surface and
/// build sheet resolve the same rule from option-ID selections, so every
/// customer-facing surface and the cart mutation agree for the same
/// product + selection.
double? restaurantEffectiveUnitPrice({
  required RestaurantDish dish,
  required double? fallbackPrice,
  Map<String, String> selections = const {},
}) {
  final basePrice = dish.price ?? fallbackPrice;
  if (basePrice == null || !basePrice.isFinite || basePrice <= 0) return null;
  var total = basePrice;
  final size = selections['size'];
  if (size != null && size.isNotEmpty) {
    for (final variant in dish.variants) {
      if (variant.name == size) {
        total += variant.priceDelta;
        break;
      }
    }
  }
  for (final group in dish.optionGroups) {
    final raw = selections[group.name];
    if (raw == null || raw.isEmpty) continue;
    final selected = raw
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toSet();
    for (final option in group.options) {
      if (selected.contains(option.name)) {
        total += option.priceDelta;
      }
    }
  }
  if (!total.isFinite || total <= 0) return null;
  return total;
}

/// The cedi form of [restaurantEffectiveUnitPrice]: the product's server
/// cedi price plus the selected size's and options' stored cedi deltas
/// (`priceDeltaGhs`), exact. [productPriceGhs] counts only when the dish is
/// priced at the catalogue's USDC price ([dish] has no price of its own, or
/// the same one): a dish repriced in its storefront configuration has no
/// cedi price. Null whenever any part is unknown; the caller then shows the
/// USDC figure. Never a conversion.
String? restaurantEffectiveUnitPriceGhs({
  required RestaurantDish dish,
  required String? productPriceGhs,
  required double? productPriceUsdc,
  Map<String, String> selections = const {},
}) {
  if (dish.price != null && dish.price != productPriceUsdc) return null;
  final chosen = <ChosenOptionPrice>[];
  final size = selections['size'];
  if (size != null && size.isNotEmpty) {
    for (final variant in dish.variants) {
      if (variant.name == size) {
        chosen.add((
          usdcDelta: variant.priceDelta,
          ghsDeltaPesewas: variant.priceDeltaGhsPesewas,
        ));
        break;
      }
    }
  }
  for (final group in dish.optionGroups) {
    final raw = selections[group.name];
    if (raw == null || raw.isEmpty) continue;
    final selected = raw
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toSet();
    for (final option in group.options) {
      if (selected.contains(option.name)) {
        chosen.add((
          usdcDelta: option.priceDelta,
          ghsDeltaPesewas: option.priceDeltaGhsPesewas,
        ));
      }
    }
  }
  return cediUnitPrice(productPriceGhs, chosen);
}
