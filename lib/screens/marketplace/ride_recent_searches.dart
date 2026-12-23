// =============================================================================
// RIDE: RECENT SEARCHES AND THE OPERATOR SET
//
// Two small conveniences for the departure board (ride_search_screen.dart),
// kept out of the screen so they can be tested on their own.
//
//   • Recent from / to searches. A passenger who travels the same road keeps
//     coming back to it, so the board offers the roads they last searched as
//     one-tap chips. The list is scoped to the signed
//     in account so two members sharing a phone never see each other's roads,
//     and nothing is kept at all until someone is signed in. Only an
//     intentional search is recorded — opening a departure, not every town
//     tapped while browsing — and the passenger can clear the list.
//
//   • The operators on the board. The "every operator" board can be narrowed
//     to one coach company; the choices are simply the operators that already
//     appear on the day, so no new route is called. The narrowing itself
//     reuses the search route's existing businessProfileId filter.
// =============================================================================

import 'dart:convert';
import 'package:azaman/config.dart';
import 'package:azaman/services/api_client.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/auth_provider.dart';

/// A from / to pair a passenger searched. Either end may be null ("Any town"),
/// but a search with neither end set is nothing and is never kept.
@immutable
class RideRecentSearch {
  final String? from;
  final String? to;

  const RideRecentSearch({this.from, this.to});

  /// Neither end is set, so there is nothing worth remembering.
  bool get isEmpty =>
      (from == null || from!.isEmpty) && (to == null || to!.isEmpty);

  Map<String, dynamic> toJson() => {
    if (from != null && from!.isNotEmpty) 'from': from,
    if (to != null && to!.isNotEmpty) 'to': to,
  };

  factory RideRecentSearch.fromJson(Map<String, dynamic> json) {
    String? clean(dynamic v) {
      final t = v?.toString().trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    return RideRecentSearch(from: clean(json['from']), to: clean(json['to']));
  }

  @override
  bool operator ==(Object other) =>
      other is RideRecentSearch && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// The most recent intentional searches, newest first, at most [maxRecents].
class RideRecentSearches extends StateNotifier<List<RideRecentSearch>> {
  RideRecentSearches(this._scope, {ApiClient? server})
    : _server = server,
      super(const []) {
    if (_key == null) return;
    if (server != null) {
      _sync('GET');
    } else {
      _load();
    }
  }

  // Only the local preview uses preferences. Real accounts share the same
  // authenticated history across devices. Queue operations so a delayed
  // initial fetch or save cannot put cleared routes back on the screen.
  final ApiClient? _server;
  static const _path = '/marketplace/transit/recent';
  Future<bool> _tail = Future.value(true);
  Future<bool> _sync(String method, [RideRecentSearch? search]) {
    return _tail = _tail.then((_) async {
      if (!mounted || _key == null) return false;
      try {
        final response = await switch (method) {
          'POST' => _server!.post(_path, search!.toJson()),
          'DELETE' => _server!.delete(_path),
          _ => _server!.get(_path),
        };
        if (!mounted || response.statusCode != 200) return false;
        final data = jsonDecode(response.body);
        if (data is! Map || data['routes'] is! List) return false;
        final routes = (data['routes'] as List)
            .whereType<Map<String, dynamic>>()
            .map(RideRecentSearch.fromJson)
            .where((p) => !p.isEmpty)
            .take(maxRecents)
            .toList();
        if (method == 'DELETE' && routes.isNotEmpty) return false;
        state = routes;
        return true;
      } catch (_) {
        return false;
      }
    });
  }

  static const int maxRecents = 6;

  /// The signed-in account's public id, or null when nobody is signed in. A
  /// null scope keeps the list empty and records nothing, so an anonymous
  /// session can never read or add to an account's roads.
  final String? _scope;

  String? get _key => _scope == null || _scope.trim().isEmpty
      ? null
      : 'azm_ride_recent_searches_$_scope';

  Future<void> _load() async {
    final key = _key;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        state = [
          for (final e in decoded)
            if (e is Map<String, dynamic>) RideRecentSearch.fromJson(e),
        ].where((s) => !s.isEmpty).take(maxRecents).toList();
      }
    } catch (e) {
      // A corrupt or unreadable list is just "no recent searches".
      debugPrint('ride recent searches: could not read ($e)');
    }
  }

  /// Keeps [search] as the newest road, dropping an earlier copy of it and any
  /// overflow past [maxRecents]. A no-op when nobody is signed in or when the
  /// search has neither end set.
  Future<void> record(RideRecentSearch search) async {
    final key = _key;
    if (key == null || search.isEmpty) return;
    if (_server != null) {
      await _sync('POST', search);
      return;
    }
    final next = <RideRecentSearch>[
      search,
      ...state.where((s) => s != search),
    ].take(maxRecents).toList();
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode([for (final s in next) s.toJson()]),
      );
    } catch (e) {
      debugPrint('ride recent searches: could not save ($e)');
    }
  }

  /// Forgets every remembered road for this account.
  Future<bool> clear() async {
    if (_server != null) return _sync('DELETE');
    state = const [];
    final key = _key;
    if (key == null) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.remove(key);
    } catch (e) {
      debugPrint('ride recent searches: could not clear ($e)');
      return false;
    }
  }
}

final rideRecentSearchesProvider =
    StateNotifierProvider<RideRecentSearches, List<RideRecentSearch>>((ref) {
      final scope = ref.watch(
        authProvider.select(
          (auth) => auth.isAuthenticated ? auth.user?.azamanId : null,
        ),
      );
      return RideRecentSearches(
        scope,
        server: AppConfig.demoMode ? null : ref.watch(apiClientProvider),
      );
    });

/// One coach company on the board: the id the search route filters by and the
/// name to show on its chip.
typedef RideOperator = ({String id, String name});

/// The distinct operators in [departures], in the order they first appear.
/// Departures without a business id are skipped, because the search route
/// narrows by business id and an id-less row cannot be asked for.
List<RideOperator> rideOperatorsOf(Iterable<RideDeparture> departures) {
  final seen = <String>{};
  final out = <RideOperator>[];
  for (final d in departures) {
    final id = d.businessProfileId.trim();
    if (id.isEmpty || !seen.add(id)) continue;
    final name = (d.operatorName == null || d.operatorName!.trim().isEmpty)
        ? d.routeName
        : d.operatorName!.trim();
    out.add((id: id, name: name));
  }
  return out;
}
