// =============================================================================
// CART PROVIDER — Phase 12 (Marketplace Cart)
// =============================================================================

import 'dart:convert';
import 'package:azaman/marketplace/shop/product_stock.dart' show CountedChoices;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/store_price.dart'
    show cediPesewas, pesewasToGhsString;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/utils/az_money.dart';

@immutable
class CartItem {
  final String productId;
  final String name;

  /// The line's USDC unit price, or null when the product has none (priced
  /// in cedis only). Never 0 for unknown.
  final double? unitPrice;

  /// The line's exact cedi unit price ("55.50": the server's cedi price plus
  /// any stored option cedi deltas), or null when it is not known. When every
  /// line has one, the cart is checked out in cedis
  /// ([CartState.checkoutCurrency]); the server prices it again itself.
  final String? unitPriceGhs;
  final int quantity;

  /// Last disclosed product-wide limit. Local only, never a reservation.
  final int? stockLimit;
  final CountedChoices? stockChoices;
  final String? imageUrl;
  final String? notes;

  /// What the kitchen should know about this one: "no pepper".
  final String? request;
  final String? category;
  final Map<String, String> variants;

  const CartItem({
    required this.productId,
    required this.name,
    this.unitPrice,
    required this.quantity,
    this.stockLimit,
    this.stockChoices,
    this.unitPriceGhs,
    this.imageUrl,
    this.notes,
    this.request,
    this.category,
    this.variants = const {},
  });

  /// The exact cedi line total ("111.00"), or null when the line has no cedi
  /// price. Never 0 for unknown.
  String? get lineTotalGhs {
    final p = cediPesewas(unitPriceGhs);
    return p == null ? null : pesewasToGhsString(p * quantity);
  }

  /// The USDC line total, or null for a cedi-only line.
  double? get lineTotal => unitPrice == null ? null : unitPrice! * quantity;

  String get lineKey {
    final entries = variants.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    // Two plates asked for differently are two lines.
    final asked = request == null ? '' : '#$request';
    if (entries.isEmpty) return '$productId$asked';
    return '$productId:${entries.map((entry) => '${entry.key}=${entry.value}').join('|')}$asked';
  }

  CartItem copyWith({
    int? quantity,
    String? notes,
    int? stockLimit,
    CountedChoices? stockChoices,
  }) => CartItem(
    productId: productId,
    name: name,
    unitPrice: unitPrice,
    unitPriceGhs: unitPriceGhs,
    quantity: quantity ?? this.quantity,
    stockLimit: stockLimit ?? this.stockLimit,
    stockChoices: stockChoices ?? this.stockChoices,
    imageUrl: imageUrl,
    notes: notes ?? this.notes,
    request: request,
    category: category,
    variants: variants,
  );

  Map<String, dynamic> toCheckoutJson() => {
    'productId': productId,
    'quantity': quantity,
    if (request != null)
      'notes': request
    else if (notes != null && notes!.isNotEmpty)
      'notes': notes,
    if (variants.isNotEmpty) 'variants': Map<String, String>.from(variants),
  };

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'name': name,
    if (unitPrice != null) 'unitPrice': unitPrice,
    if (unitPriceGhs != null) 'unitPriceGhs': unitPriceGhs,
    'quantity': quantity,
    if (stockLimit != null) 'stockLimit': stockLimit,
    ...?stockChoices?.toJson(),
    'imageUrl': imageUrl,
    'notes': notes,
    if (request != null) 'request': request,
    'category': category,
    'variants': variants,
  };

  factory CartItem.fromJson(Map<String, dynamic> json) {
    final rawVariants = json['variants'];
    final variants = rawVariants is Map
        ? Map<String, String>.fromEntries(
            rawVariants.entries.map(
              (entry) => MapEntry(entry.key.toString(), entry.value.toString()),
            ),
          )
        : const <String, String>{};
    return CartItem(
      productId: json['productId'] as String,
      name: json['name'] as String,
      unitPrice: (json['unitPrice'] is num && (json['unitPrice'] as num) > 0)
          ? (json['unitPrice'] as num).toDouble()
          : null,
      unitPriceGhs: AzMoney.ghsExact(json['unitPriceGhs'] as String?) == null
          ? null
          : (json['unitPriceGhs'] as String).trim(),
      quantity: json['quantity'] as int,
      stockLimit: json['stockLimit'] as int?,
      stockChoices: CountedChoices.read(json),
      imageUrl: json['imageUrl'] as String?,
      notes: json['notes'] as String?,
      request: json['request'] as String?,
      category: json['category'] as String?,
      variants: Map<String, String>.unmodifiable(variants),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CartItem && lineKey == other.lineKey;

  @override
  int get hashCode => lineKey.hashCode;
}

@immutable
class CartState {
  // A choice belongs to this open basket only. Never persist an address in chat.
  final String? selectedFulfilment;

  String get fulfilment =>
      selectedFulfilment ??
      (items.any((i) => i.notes == 'Delivery') ? 'DELIVERY' : 'PICKUP');

  final String? businessProfileId;
  final String? businessName;
  final String? experiencePreset;
  final List<CartItem> items;
  final bool isCheckingOut;

  /// The store is one of Azaman's own testing businesses: the cart and the
  /// checkout say so, and no real money is taken.
  final bool isTesting;

  const CartState({
    this.selectedFulfilment,
    this.businessProfileId,
    this.businessName,
    this.experiencePreset,
    this.items = const [],
    this.isCheckingOut = false,
    this.isTesting = false,
  });

  bool get isEmpty => items.isEmpty;

  int? _knownLimit(String productId) {
    int? limit;
    for (final line in items) {
      final count = line.stockLimit;
      if (line.productId == productId &&
          count != null &&
          (limit == null || count < limit)) {
        limit = count;
      }
    }
    return limit;
  }

  CountedChoices? _knownChoices(String productId) => items
      .where((i) => i.productId == productId && i.stockChoices != null)
      .firstOrNull
      ?.stockChoices;

  /// Different colours and notes still draw from the selected size. A
  /// product-wide count also caps the total across every size.
  int? remainingStock(
    String? business,
    String productId, [
    int? limit,
    CountedChoices? choices,
    Map<String, String> variants = const {},
  ]) {
    final same = business == businessProfileId;
    if (same) {
      limit ??= _knownLimit(productId);
      choices ??= _knownChoices(productId);
    }
    final group = choices?.group;
    final name = variants[group];
    final choiceLimit = choices?.limits[name];
    if (limit == null && choiceLimit == null) return null;
    var units = 0;
    var selected = 0;
    if (same) {
      for (final line in items) {
        if (line.productId != productId) continue;
        units += line.quantity;
        if (line.variants[group] == name) selected += line.quantity;
      }
    }
    final all = limit == null ? null : (units >= limit ? 0 : limit - units);
    if (choiceLimit == null) return all;
    final left = selected >= choiceLimit ? 0 : choiceLimit - selected;
    return all != null && all < left ? all : left;
  }

  int? _remainingFor(CartItem item) => remainingStock(
    businessProfileId,
    item.productId,
    null,
    null,
    item.variants,
  );

  bool canIncrease(CartItem item) => _remainingFor(item) != 0;

  int get itemCount => items.fold(0, (sum, item) => sum + item.quantity);

  /// The USDC subtotal, only when every line has a USDC price; null
  /// otherwise (never a partial sum).
  double? get subtotalUsdc {
    if (items.isEmpty) return null;
    var sum = 0.0;
    for (final item in items) {
      final line = item.lineTotal;
      if (line == null) return null;
      sum += line;
    }
    return sum;
  }

  /// Kept for change detection (animations); never shown as a price.
  double get subtotal => subtotalUsdc ?? 0;

  /// The currency the cart is checked out in: cedis whenever every line has
  /// a cedi price (cedis are authoritative), else USDC when every line has a
  /// USDC price, else null (a mix the server cannot charge as one order).
  String? get checkoutCurrency {
    if (items.isEmpty) return null;
    if (subtotalGhs != null) return 'GHS';
    if (subtotalUsdc != null) return 'USDC';
    return null;
  }

  /// The total as the customer reads it: "GH₵ 111.00", "12.50 USDC", or
  /// null when the cart cannot be priced as one order.
  String? get totalLabel {
    final ghs = subtotalGhs;
    if (ghs != null) return AzMoney.ghsExact(ghs);
    final usdc = subtotalUsdc;
    if (usdc != null) return '${AzMoney.amount(usdc)} USDC';
    return null;
  }

  /// Whether this cart is paid in cedis (every line has a cedi price).
  bool get paysInCedi => checkoutCurrency == 'GHS';

  /// Why a line with these prices cannot join this cart, or null when it
  /// can. One order is paid in one currency: after adding it, every line must
  /// have a cedi price, or every line a USDC price. A line with neither price
  /// is never added.
  String? refusalFor({double? unitPrice, String? unitPriceGhs}) {
    final hasUsdc = unitPrice != null && unitPrice.isFinite && unitPrice > 0;
    final hasGhs = (cediPesewas(unitPriceGhs) ?? 0) > 0;
    if (!hasUsdc && !hasGhs) return 'no price';
    final allGhs =
        hasGhs && items.every((i) => (cediPesewas(i.unitPriceGhs) ?? 0) > 0);
    final allUsdc = hasUsdc && items.every((i) => i.unitPrice != null);
    if (!allGhs && !allUsdc) return 'mixed';
    return null;
  }

  /// The cedi subtotal ("111.00"), exact, only when every line has a cedi
  /// price; null otherwise (never a partial sum, never a conversion).
  String? get subtotalGhs {
    if (items.isEmpty) return null;
    var pesewas = 0;
    for (final item in items) {
      final p = cediPesewas(item.unitPriceGhs);
      if (p == null) return null;
      pesewas += p * item.quantity;
    }
    return pesewasToGhsString(pesewas);
  }

  List<Map<String, dynamic>> toCheckoutItems() =>
      items.map((item) => item.toCheckoutJson()).toList(growable: false);

  CartState copyWith({
    String? selectedFulfilment,
    String? businessProfileId,
    String? businessName,
    String? experiencePreset,
    List<CartItem>? items,
    bool? isCheckingOut,
    bool? isTesting,
    bool clearBusiness = false,
  }) => CartState(
    selectedFulfilment:
        clearBusiness ||
            (businessProfileId != null &&
                businessProfileId != this.businessProfileId)
        ? null
        : selectedFulfilment ?? this.selectedFulfilment,
    businessProfileId: clearBusiness
        ? null
        : (businessProfileId ?? this.businessProfileId),
    businessName: clearBusiness ? null : (businessName ?? this.businessName),
    experiencePreset: clearBusiness
        ? null
        : (experiencePreset ?? this.experiencePreset),
    items: items ?? this.items,
    isCheckingOut: isCheckingOut ?? this.isCheckingOut,
    isTesting: !clearBusiness && (isTesting ?? this.isTesting),
  );

  Map<String, dynamic> toPersistJson() => {
    'businessProfileId': businessProfileId,
    'businessName': businessName,
    if (items.isNotEmpty && experiencePreset != null)
      'experiencePreset': experiencePreset,
    if (isTesting) 'isTesting': true,
    'items': items.map((i) => i.toJson()).toList(),
  };

  factory CartState.fromPersistJson(Map<String, dynamic> json) => CartState(
    businessProfileId: json['businessProfileId'] as String?,
    businessName: json['businessName'] as String?,
    experiencePreset: json['experiencePreset'] as String?,
    isTesting: json['isTesting'] == true,
    // A saved line with neither a USDC price above zero nor an exact cedi
    // price (an older build added a cedi-only product at 0) is dropped, not
    // restored at 0: the cart must never show it as free.
    items: (json['items'] as List? ?? [])
        .whereType<Map>()
        .where((e) {
          final p = e['unitPrice'];
          final usdc = p is num && p.isFinite && p > 0;
          final ghs = AzMoney.ghsExact(e['unitPriceGhs'] as String?) != null;
          return usdc || ghs;
        })
        .map((e) => CartItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );

  static const empty = CartState();
}

// A checkout can outlive the signed-in screen. This handle is private to
// one member and provider container, and only retains a pending snapshot.
class _CheckoutSession {
  CartState? pending;
  CartNotifier? active;
}

final _checkoutSession = Provider.family<_CheckoutSession, String>(
  (ref, id) => _CheckoutSession(),
);

class CartNotifier extends StateNotifier<CartState> {
  // The legacy shared basket has no owner, so it cannot be safely assigned
  // to the first member who signs in on this device.
  final String? _storageKey;
  bool _edited = false;

  final _CheckoutSession _session;
  CartNotifier({String? ownerId}) : this._(ownerId, _CheckoutSession());

  CartNotifier._(String? ownerId, this._session)
    : _storageKey = ownerId == null || ownerId.isEmpty
          ? null
          : 'azaman_cart_v2:$ownerId',
      super(_session.pending ?? CartState.empty) {
    _session.active = this;
    if (_session.pending == null) _loadFromStorage();
  }

  Future<void> _loadFromStorage() async {
    final key = _storageKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _edited) return;
      final raw = prefs.getString(key);
      if (raw != null) {
        state = CartState.fromPersistJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (e) {
      debugPrint('[Cart] Failed to load from storage: $e');
    }
  }

  Future<void> _persist() async {
    _edited = true;
    _session.pending = null;
    if (state.isCheckingOut) state = state.copyWith(isCheckingOut: false);
    final key = _storageKey;
    if (key == null) return;
    try {
      final snapshot = jsonEncode(state.toPersistJson());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, snapshot);
    } catch (e) {
      debugPrint('[Cart] Failed to persist: $e');
    }
  }

  bool addItem({
    required String businessProfileId,
    required String businessName,
    required String productId,
    required String name,
    double? unitPrice,
    String? unitPriceGhs,
    String? imageUrl,
    String? category,
    String? experiencePreset,
    int quantity = 1,
    int? stockLimit,
    CountedChoices? stockChoices,
    String? notes,
    String? request,
    Map<String, String> variants = const {},
  }) {
    if (state.businessProfileId != null &&
        state.businessProfileId != businessProfileId &&
        state.items.isNotEmpty) {
      return false;
    }

    // Never a line without a price, never one that cannot be paid together
    // with the rest. Callers check [CartState.refusalFor] first to say why.
    final sameStore =
        state.businessProfileId == businessProfileId || state.items.isEmpty;
    final probe = sameStore ? state : CartState.empty;
    if (probe.refusalFor(unitPrice: unitPrice, unitPriceGhs: unitPriceGhs) !=
        null) {
      return false;
    }

    stockLimit ??= state._knownLimit(productId);
    stockChoices ??= state._knownChoices(productId);
    if (stockChoices != null &&
        !stockChoices.limits.containsKey(variants[stockChoices.group])) {
      return false;
    }
    final remaining = state.remainingStock(
      businessProfileId,
      productId,
      stockLimit,
      stockChoices,
      variants,
    );
    if (quantity < 1 || (remaining != null && quantity > remaining)) {
      return false;
    }
    final normalizedVariants = Map<String, String>.unmodifiable(
      Map<String, String>.from(variants),
    );
    final incoming = CartItem(
      productId: productId,
      name: name,
      unitPrice: unitPrice != null && unitPrice.isFinite && unitPrice > 0
          ? unitPrice
          : null,
      unitPriceGhs: AzMoney.ghsExact(unitPriceGhs) == null
          ? null
          : unitPriceGhs!.trim(),
      quantity: quantity,
      stockLimit: stockLimit,
      stockChoices: stockChoices,
      imageUrl: imageUrl,
      notes: notes,
      request: request?.trim().isEmpty ?? true ? null : request!.trim(),
      category: category,
      variants: normalizedVariants,
    );
    final existingIdx = state.items.indexWhere(
      (i) => i.lineKey == incoming.lineKey,
    );
    final newItems = [
      for (final line in state.items)
        if (line.productId == productId &&
            (stockLimit != null || stockChoices != null))
          line.copyWith(stockLimit: stockLimit, stockChoices: stockChoices)
        else
          line,
    ];
    if (existingIdx >= 0) {
      final existing = newItems[existingIdx];
      newItems[existingIdx] = existing.copyWith(
        quantity: existing.quantity + quantity,
        notes: notes ?? existing.notes,
      );
    } else {
      newItems.add(incoming);
    }
    state = state.copyWith(
      businessProfileId: businessProfileId,
      businessName: businessName,
      experiencePreset: experiencePreset ?? state.experiencePreset,
      items: newItems,
      isTesting:
          state.isTesting && state.businessProfileId == businessProfileId,
    );
    _persist();
    return true;
  }

  void startNewCart({
    required String businessProfileId,
    required String businessName,
    String? experiencePreset,
  }) {
    state = CartState(
      businessProfileId: businessProfileId,
      businessName: businessName,
      experiencePreset: experiencePreset,
    );
    _persist();
  }

  /// Remembers whether the basket's store is one of Azaman's own testing
  /// businesses. Called by the page that added to the basket, which knows the
  /// store; does nothing when the basket belongs to another store.
  void markTestingStore(String businessProfileId, bool testing) {
    // A background store refresh must not release a submitted basket. On
    // refusal, checkout explicitly applies the server's testing flag.
    if (state.isCheckingOut ||
        state.businessProfileId != businessProfileId ||
        state.isTesting == testing) {
      return;
    }
    state = state.copyWith(isTesting: testing);
    _persist();
  }

  void updateLineQuantity(String lineKey, int quantity) {
    if (quantity <= 0) {
      removeLine(lineKey);
      return;
    }
    final line = state.items.where((i) => i.lineKey == lineKey).firstOrNull;
    if (line == null) return;
    final left = state._remainingFor(line);
    if (left != null && quantity - line.quantity > left) return;
    state = state.copyWith(
      items: state.items
          .map((i) => i.lineKey == lineKey ? i.copyWith(quantity: quantity) : i)
          .toList(),
    );
    _persist();
  }

  void updateQuantity(String productId, int quantity) {
    final item = state.items.cast<CartItem?>().firstWhere(
      (i) => i?.productId == productId,
      orElse: () => null,
    );
    if (item == null) return;
    updateLineQuantity(item.lineKey, quantity);
  }

  void incrementLine(String lineKey) => updateLineQuantity(
    lineKey,
    state.items.firstWhere((i) => i.lineKey == lineKey).quantity + 1,
  );
  void decrementLine(String lineKey) => updateLineQuantity(
    lineKey,
    state.items.firstWhere((i) => i.lineKey == lineKey).quantity - 1,
  );
  void incrementItem(String productId) => incrementLine(
    state.items.firstWhere((i) => i.productId == productId).lineKey,
  );
  void decrementItem(String productId) => decrementLine(
    state.items.firstWhere((i) => i.productId == productId).lineKey,
  );

  void removeLine(String lineKey) {
    final newItems = state.items.where((i) => i.lineKey != lineKey).toList();
    state = state.copyWith(items: newItems, clearBusiness: newItems.isEmpty);
    _persist();
  }

  /// Puts a line the customer just removed back where it was ("Undo"). Does
  /// nothing when the cart has since moved to another store or already holds
  /// the line. Local only: the cart is not sent anywhere until checkout.
  bool restoreLine(
    CartItem item,
    int index, {
    required String? businessProfileId,
    required String? businessName,
    required String? experiencePreset,
  }) {
    if (!mounted || state.items.any((i) => i.lineKey == item.lineKey)) {
      return false;
    }
    if (state.items.isNotEmpty &&
        state.businessProfileId != businessProfileId) {
      return false;
    }
    // A removed line can predate a newer count on another variant. Undo
    // must keep that count even when inserted first or later left alone.
    final limit = state._knownLimit(item.productId) ?? item.stockLimit;
    final choices = state._knownChoices(item.productId) ?? item.stockChoices;
    if (choices != null &&
        !choices.limits.containsKey(item.variants[choices.group])) {
      return false;
    }
    final remaining = state.remainingStock(
      businessProfileId,
      item.productId,
      limit,
      choices,
      item.variants,
    );
    if (remaining != null && item.quantity > remaining) return false;
    final items =
        [
          for (final line in state.items)
            if (line.productId == item.productId &&
                (limit != null || choices != null))
              line.copyWith(stockLimit: limit, stockChoices: choices)
            else
              line,
        ]..insert(
          index.clamp(0, state.items.length),
          item.copyWith(stockLimit: limit, stockChoices: choices),
        );
    state = state.copyWith(
      businessProfileId: businessProfileId,
      businessName: businessName,
      experiencePreset: experiencePreset ?? state.experiencePreset,
      items: items,
      isTesting:
          state.isTesting && state.businessProfileId == businessProfileId,
    );
    _persist();
    return true;
  }

  void removeItem(String productId) {
    final newItems = state.items
        .where((i) => i.productId != productId)
        .toList();
    state = state.copyWith(items: newItems, clearBusiness: newItems.isEmpty);
    _persist();
  }

  void updateNotesForLine(String lineKey, String notes) {
    state = state.copyWith(
      items: state.items
          .map((i) => i.lineKey == lineKey ? i.copyWith(notes: notes) : i)
          .toList(),
    );
    _persist();
  }

  void updateNotes(String productId, String notes) {
    final item = state.items.cast<CartItem?>().firstWhere(
      (i) => i?.productId == productId,
      orElse: () => null,
    );
    if (item == null) return;
    updateNotesForLine(item.lineKey, notes);
  }

  void chooseFulfilment(String store, String mode) {
    if (state.businessProfileId != store ||
        state.isEmpty ||
        state.isCheckingOut ||
        (mode != 'PICKUP' && mode != 'DELIVERY') ||
        state.selectedFulfilment == mode) {
      return;
    }
    state = state.copyWith(selectedFulfilment: mode);
  }

  void clearCart() {
    final presentationPreset = state.experiencePreset;
    state = CartState(experiencePreset: presentationPreset);
    _persist();
  }

  /// Puts a saved basket back as the current cart (the caller has already
  /// saved or cleared whatever was here).
  void restore(CartState saved) {
    state = CartState(
      businessProfileId: saved.businessProfileId,
      businessName: saved.businessName,
      experiencePreset: saved.experiencePreset,
      isTesting: saved.isTesting,
      items: List<CartItem>.unmodifiable(saved.items),
    );
    _persist();
  }

  @override
  void dispose() {
    if (identical(_session.active, this)) _session.active = null;
    super.dispose();
  }

  /// Only the request that captured this basket can consume it. A replacement
  /// basket can start its own checkout while the old response is in flight.
  CartState? beginCheckout() {
    if (state.isCheckingOut || state.isEmpty) return null;
    final snapshot = state.copyWith(isCheckingOut: true);
    _session.pending = snapshot;
    state = snapshot;
    return snapshot;
  }

  bool ownsCheckout(CartState snapshot) =>
      mounted &&
      identical(_session.pending, snapshot) &&
      identical(state, snapshot);

  bool finishCheckout(CartState snapshot, {bool confirmed = false}) {
    if (!identical(_session.pending, snapshot)) return false;
    _session.pending = null;
    final active = _session.active;
    if (active == null) {
      if (confirmed) _clearSubmittedBasket(snapshot);
      return false;
    }
    if (!identical(active.state, snapshot)) return false;
    if (confirmed) {
      active.clearCart();
      // Only the original session may open payment or show a receipt.
      return identical(active, this);
    }
    active.state = snapshot.copyWith(isCheckingOut: false);
    return false;
  }

  Future<void> _clearSubmittedBasket(CartState snapshot) async {
    final key = _storageKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(key) == jsonEncode(snapshot.toPersistJson())) {
        await prefs.remove(key);
      }
    } catch (e) {
      debugPrint('[Cart] Failed to retire submitted basket: $e');
    }
  }
}

final cartProvider = StateNotifierProvider<CartNotifier, CartState>((ref) {
  final id = ref.watch(authProvider.select((auth) => auth.user?.id));
  if (id == null || id.isEmpty) return CartNotifier();
  return CartNotifier._(id, ref.watch(_checkoutSession(id)));
});
