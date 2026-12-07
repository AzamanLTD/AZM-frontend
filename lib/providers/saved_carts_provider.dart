// =============================================================================
// SAVED BASKETS — carts a member set aside to come back to.
//
// The app holds one live cart at a time (one store). Saving it for later
// moves it here, one per store (saving again replaces that store's earlier
// basket), newest first, kept on the device like the live cart. Restoring
// moves it back. Prices are whatever the lines were saved with: checkout
// re-prices on the server, so a stale saved price can never be charged.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/cart_provider.dart';

class SavedBasket {
  const SavedBasket({required this.cart, required this.savedAt});

  final CartState cart;
  final DateTime savedAt;

  String get businessProfileId => cart.businessProfileId!;

  Map<String, dynamic> toJson() => {
    'cart': cart.toPersistJson(),
    'savedAt': savedAt.toIso8601String(),
  };

  static SavedBasket? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final cartJson = raw['cart'];
    if (cartJson is! Map) return null;
    final cart = CartState.fromPersistJson(Map<String, dynamic>.from(cartJson));
    if (cart.businessProfileId == null || cart.isEmpty) return null;
    final savedAt = DateTime.tryParse('${raw['savedAt']}');
    return SavedBasket(cart: cart, savedAt: savedAt ?? DateTime.now());
  }
}

class SavedBasketsNotifier extends StateNotifier<List<SavedBasket>> {
  SavedBasketsNotifier() : super(const []) {
    _load();
  }

  static const storageKey = 'azaman_saved_baskets_v1';

  /// A device keeps the latest few; older ones drop off.
  static const maxBaskets = 12;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      state = [
        for (final entry in list)
          if (SavedBasket.fromJson(entry) case final basket?) basket,
      ];
    } catch (e) {
      debugPrint('[SavedBaskets] Failed to load: $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode([for (final b in state) b.toJson()]),
      );
    } catch (e) {
      debugPrint('[SavedBaskets] Failed to persist: $e');
    }
  }

  SavedBasket? forBusiness(String businessProfileId) {
    for (final b in state) {
      if (b.businessProfileId == businessProfileId) return b;
    }
    return null;
  }

  /// Keeps [cart] for later. Returns false when there is nothing to keep.
  bool save(CartState cart, {DateTime? now}) {
    if (cart.isEmpty || cart.businessProfileId == null) return false;
    final basket = SavedBasket(
      cart: CartState(
        businessProfileId: cart.businessProfileId,
        businessName: cart.businessName,
        experiencePreset: cart.experiencePreset,
        items: cart.items,
      ),
      savedAt: now ?? DateTime.now(),
    );
    state = [
      basket,
      for (final b in state)
        if (b.businessProfileId != cart.businessProfileId) b,
    ].take(maxBaskets).toList(growable: false);
    _persist();
    return true;
  }

  /// Takes the store's saved basket out of the list (to restore it).
  SavedBasket? take(String businessProfileId) {
    final basket = forBusiness(businessProfileId);
    if (basket == null) return null;
    state = [
      for (final b in state)
        if (b.businessProfileId != businessProfileId) b,
    ];
    _persist();
    return basket;
  }

  void discard(String businessProfileId) => take(businessProfileId);
}

final savedBasketsProvider =
    StateNotifierProvider<SavedBasketsNotifier, List<SavedBasket>>(
      (ref) => SavedBasketsNotifier(),
    );

/// Saves the live cart for later and empties it.
bool saveCartForLater(WidgetRef ref) {
  final cart = ref.read(cartProvider);
  final saved = ref.read(savedBasketsProvider.notifier).save(cart);
  if (saved) ref.read(cartProvider.notifier).clearCart();
  return saved;
}

/// Brings a store's saved basket back as the live cart. Whatever was in the
/// live cart is saved for later first, so nothing is lost.
bool restoreSavedBasket(WidgetRef ref, String businessProfileId) {
  final baskets = ref.read(savedBasketsProvider.notifier);
  final current = ref.read(cartProvider);
  if (current.businessProfileId == businessProfileId && !current.isEmpty) {
    return false;
  }
  final basket = baskets.take(businessProfileId);
  if (basket == null) return false;
  if (!current.isEmpty) baskets.save(current);
  ref.read(cartProvider.notifier).restore(basket.cart);
  return true;
}
