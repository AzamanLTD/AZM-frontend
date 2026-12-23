// lib/providers/saved_businesses_provider.dart
// =============================================================================
// Saved Businesses — local wishlist backed by SharedPreferences.
//
// State: Set<String> of bizIds (e.g. {"BIZ-000001", "BIZ-000002"}).
// The old device-wide list has no owner and is never assigned to a login.
// =============================================================================
import 'dart:convert';

import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedBusinessesNotifier extends StateNotifier<Set<String>> {
  final String? _key;
  Future<void>? _loading;

  SavedBusinessesNotifier({String? ownerId})
    : _key = ownerId == null ? null : 'saved_businesses_v2:$ownerId',
      super(const {}) {
    if (_key != null) _loading = _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final raw = prefs.getString(_key!);
      if (raw == null) return;
      final list = (jsonDecode(raw) as List).map((e) => e.toString()).toSet();
      state = list;
    } catch (_) {}
  }

  Future<void> _persist() async {
    if (_key == null) return;
    final snapshot = jsonEncode(state.toList());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, snapshot);
  }

  /// Toggle the saved state for a business. Returns the new state (true = saved).
  Future<bool> toggle(String bizId) async {
    if (_loading != null) await _loading;
    if (!mounted) return false;
    final next = Set<String>.from(state);
    if (next.contains(bizId)) {
      next.remove(bizId);
    } else {
      next.add(bizId);
    }
    state = next;
    await _persist();
    return next.contains(bizId);
  }

  Future<void> remove(String bizId) async {
    if (_loading != null) await _loading;
    if (!mounted) return;
    final next = Set<String>.from(state)..remove(bizId);
    state = next;
    await _persist();
  }

  Future<void> clear() async {
    if (_loading != null) await _loading;
    if (!mounted) return;
    state = const {};
    final prefs = await SharedPreferences.getInstance();
    if (_key != null) await prefs.remove(_key);
  }
}

final savedBusinessesProvider =
    StateNotifierProvider<SavedBusinessesNotifier, Set<String>>(
      (ref) => SavedBusinessesNotifier(
        ownerId: ref.watch(authProvider.select((a) => a.user?.id)),
      ),
    );
