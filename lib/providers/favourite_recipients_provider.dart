// =============================================================================
// AZAMAN — FAVOURITE RECIPIENTS
//
// The people a member stars in the recipient sheet or on the Pay screen. They
// are shown first. The list is a convenience kept on this device (keyed by
// account so two members sharing a phone never see each other's stars); the
// username is the identity, and a starred person who is no longer a friend
// simply stops appearing because the lists are always built from live friend
// rows.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/auth_provider.dart';

class FavouriteRecipients extends StateNotifier<Set<String>> {
  FavouriteRecipients(this._scope) : super(const <String>{}) {
    _load();
  }

  final String _scope;

  String get _key => 'azm_favourite_recipients_$_scope';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        state = {...state, ...decoded.map((e) => e.toString())};
      }
    } catch (e) {
      // A corrupt or unreadable list is just "no favourites yet".
      debugPrint('favourite recipients: could not read ($e)');
    }
  }

  bool isFavourite(String? username) =>
      username != null && state.contains(username.toLowerCase());

  Future<void> toggle(String? username) async {
    if (username == null || username.isEmpty) return;
    final key = username.toLowerCase();
    final next = {...state};
    if (!next.add(key)) next.remove(key);
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(next.toList()..sort()));
    } catch (e) {
      debugPrint('favourite recipients: could not save ($e)');
    }
  }
}

final favouriteRecipientsProvider =
    StateNotifierProvider<FavouriteRecipients, Set<String>>((ref) {
      final scope = ref.watch(authProvider).user?.azamanId ?? 'anon';
      return FavouriteRecipients(scope);
    });
