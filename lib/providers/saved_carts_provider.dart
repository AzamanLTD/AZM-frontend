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

import 'package:azaman/providers/auth_provider.dart';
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
  SavedBasketsNotifier({String? ownerId})
    : _key = ownerId == null || ownerId.isEmpty
          ? null
          : 'azaman_saved_baskets_v2:$ownerId',
      super(const []) {
    _loaded = _load();
  }

  final String? _key;
  late final Future<void> _loaded;
  List<SavedBasket>? _pending;
  final _changedStores = <String>{};

  /// A device keeps the latest few; older ones drop off.
  static const maxBaskets = 12;

  Future<void> _load() async {
    final key = _key;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted && _pending == null) return;
      final raw = prefs.getString(key);
      if (raw == null) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      // A quick save may beat the initial disk read. Keep those edits in
      // front while retaining baskets from stores the member did not edit.
      final merged = [
        ...?_pending,
        for (final entry in list)
          if (SavedBasket.fromJson(entry) case final basket?)
            if (!_changedStores.contains(basket.businessProfileId)) basket,
      ].take(maxBaskets).toList(growable: false);
      if (_pending != null) _pending = merged;
      if (mounted) state = merged;
    } catch (e) {
      debugPrint('[SavedBaskets] Failed to load: $e');
    }
  }

  Future<void> _persist(String store) async {
    final key = _key;
    if (key == null) return;
    try {
      _changedStores.add(store);
      _pending = state;
      await _loaded;
      final prefs = await SharedPreferences.getInstance();
      final snapshot = jsonEncode([for (final b in _pending!) b.toJson()]);
      await prefs.setString(key, snapshot);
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
    if (!mounted ||
        cart.isCheckingOut ||
        cart.isEmpty ||
        cart.businessProfileId == null) {
      return false;
    }
    final basket = SavedBasket(
      cart: CartState(
        businessProfileId: cart.businessProfileId,
        businessName: cart.businessName,
        experiencePreset: cart.experiencePreset,
        items: cart.items,
        isTesting: cart.isTesting,
      ),
      savedAt: now ?? DateTime.now(),
    );
    state = [
      basket,
      for (final b in state)
        if (b.businessProfileId != cart.businessProfileId) b,
    ].take(maxBaskets).toList(growable: false);
    _persist(basket.businessProfileId);
    return true;
  }

  /// Takes the store's saved basket out of the list (to restore it).
  SavedBasket? take(String businessProfileId) {
    if (!mounted) return null;
    final basket = forBusiness(businessProfileId);
    if (basket == null) return null;
    state = [
      for (final b in state)
        if (b.businessProfileId != businessProfileId) b,
    ];
    _persist(businessProfileId);
    return basket;
  }

  void discard(String businessProfileId) => take(businessProfileId);
}

final savedBasketsProvider =
    StateNotifierProvider<SavedBasketsNotifier, List<SavedBasket>>(
      (ref) => SavedBasketsNotifier(
        ownerId: ref.watch(authProvider.select((a) => a.user?.id)),
      ),
    );

/// How many baskets wait to be ordered: the one being filled and those kept
/// for later. What the cart in the bottom bar counts.
final cartWaitingProvider = Provider<int>((ref) {
  final filling = ref.watch(cartProvider.select((c) => !c.isEmpty));
  return ref.watch(savedBasketsProvider.select((b) => b.length)) +
      (filling ? 1 : 0);
});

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
  if (current.isCheckingOut) return false;
  if (current.businessProfileId == businessProfileId && !current.isEmpty) {
    return false;
  }
  final basket = baskets.take(businessProfileId);
  if (basket == null) return false;
  if (!current.isEmpty) baskets.save(current);
  ref.read(cartProvider.notifier).restore(basket.cart);
  return true;
}
