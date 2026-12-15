// =============================================================================
// THE MARKETPLACE ORDER
//
// The user holds and drags the portholes into the order they like. Stored on
// this phone only for now (SharedPreferences): the server's general
// preferences endpoint replaces the whole blob, so writing to it from here
// would wipe the other values kept there. The backend need is recorded in
// AZM-Planning/design-notes/2026-12-15_marketplace-order-backend-needs.md.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';

/// Pure helpers for the order list.
abstract final class PortholeOrder {
  /// A stored list is used only if it is exactly the five verticals, each
  /// once. Anything else (a missing key, a duplicate, an unknown name, a
  /// vertical added later) falls back to the default order.
  static List<PortholeVertical> parse(List<String>? raw) {
    if (raw == null || raw.length != PortholeVertical.values.length) {
      return PortholeVertical.defaultOrder;
    }
    final out = <PortholeVertical>[];
    for (final name in raw) {
      PortholeVertical? found;
      for (final v in PortholeVertical.values) {
        if (v.name == name) found = v;
      }
      if (found == null || out.contains(found)) {
        return PortholeVertical.defaultOrder;
      }
      out.add(found);
    }
    return out;
  }

  static List<String> serialise(List<PortholeVertical> order) => [
    for (final v in order) v.name,
  ];

  /// Moves the item at [from] to [to]. Out-of-range indexes leave the list
  /// unchanged.
  static List<PortholeVertical> move(
    List<PortholeVertical> order,
    int from,
    int to,
  ) {
    if (from < 0 || from >= order.length || to < 0 || to >= order.length) {
      return List<PortholeVertical>.of(order);
    }
    final next = List<PortholeVertical>.of(order);
    final item = next.removeAt(from);
    next.insert(to, item);
    return next;
  }
}

const String kPortholeOrderKey = 'azaman_marketplace_porthole_order';

class PortholeOrderNotifier extends Notifier<List<PortholeVertical>> {
  @override
  List<PortholeVertical> build() {
    Future<void>.microtask(_load);
    return PortholeVertical.defaultOrder;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = PortholeOrder.parse(p.getStringList(kPortholeOrderKey));
    } catch (_) {
      // Unreadable storage: keep the default order.
    }
  }

  Future<void> set(List<PortholeVertical> order) async {
    state = List<PortholeVertical>.unmodifiable(order);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(kPortholeOrderKey, PortholeOrder.serialise(order));
    } catch (_) {
      // The order still holds for this session.
    }
  }
}

final portholeOrderProvider =
    NotifierProvider<PortholeOrderNotifier, List<PortholeVertical>>(
      PortholeOrderNotifier.new,
    );
