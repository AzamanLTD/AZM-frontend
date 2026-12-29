import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/auth_provider.dart';

/// Fixed, broad marketplace categories. A new taxonomy value must be reviewed
/// before it can be recorded. Never persist free-form store or search text.
const _groups = {
  'RETAIL': {
    'RETAIL_FASHION',
    'RETAIL_ELECTRONICS',
    'RETAIL_GROCERIES',
    'RETAIL_PHONES',
    'RETAIL_FURNITURE',
  },
  'FOOD_BEVERAGE': {
    'RESTAURANT_FINE_DINING',
    'RESTAURANT_CASUAL',
    'RESTAURANT_FAST_FOOD',
    'RESTAURANT_STREET_FOOD',
    'CAFE_COFFEE',
    'BAKERY',
    'CATERING',
  },
};

String? _topic(BusinessProfile store) {
  final key = store.subcategory;
  return _groups[store.category]?.contains(key) == true ? key : null;
}

bool _eligible(BusinessProfile store, String account) =>
    store.id.isNotEmpty &&
    store.id != 'null' &&
    store.bizId.trim().isNotEmpty &&
    store.businessName.trim().isNotEmpty &&
    store.isVerified &&
    !store.isSuspended &&
    !store.isTesting &&
    store.userId > 0 &&
    store.userId.toString() != account &&
    _topic(store) != null;

class StoreInterests {
  const StoreInterests({
    this.enabled = false,
    this.counts = const {},
    this.loading = false,
    this.saving = false,
    this.failed = false,
  });

  final bool enabled, loading, saving, failed;
  final Map<String, int> counts;

  List<BusinessProfile> suggestions(
    BusinessProfile current,
    List<BusinessProfile> catalogue,
    String account,
    Map<int, bool> blocked,
  ) {
    if (!enabled ||
        failed ||
        saving ||
        loading ||
        account.isEmpty ||
        !_eligible(current, account) ||
        blocked[current.userId] == true) {
      return const [];
    }
    final ids = {current.id};
    final codes = {current.bizId.toUpperCase()};
    final ranked = <({int index, int score, BusinessProfile store})>[];
    for (final (index, store) in catalogue.indexed) {
      if (store.category != current.category ||
          !_eligible(store, account) ||
          blocked[store.userId] == true ||
          !ids.add(store.id) ||
          !codes.add(store.bizId.toUpperCase())) {
        continue;
      }
      final key = _topic(store)!;
      final score = (counts[key] ?? 0) + (key == _topic(current) ? 2 : 0);
      if (score > 0) ranked.add((index: index, score: score, store: store));
    }
    ranked.sort(
      (a, b) => a.score == b.score
          ? a.index.compareTo(b.index)
          : b.score.compareTo(a.score),
    );
    return ranked.take(3).map((row) => row.store).toList(growable: false);
  }
}

final storeInterestAccountProvider = Provider<String?>((ref) {
  final id = ref.watch(
    authProvider.select((auth) => auth.isAuthenticated ? auth.user?.id : null),
  );
  return id == null || id.isEmpty ? null : id;
});

final storeInterestsProvider =
    StateNotifierProvider<StoreInterestController, StoreInterests>((ref) {
      return StoreInterestController(ref.watch(storeInterestAccountProvider));
    });

/// Changes are serialised. A clear or opt-out queued behind a visit must win.
/// Only the presence of a valid enabled preference grants permission.
class StoreInterestController extends StateNotifier<StoreInterests> {
  StoreInterestController(this._account, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(StoreInterests(loading: _account != null)) {
    _tail = _load();
  }

  final String? _account;
  final DateTime Function() _clock;
  // A coarse reset day for the whole set, never a time for individual visits.
  int get _today =>
      _clock().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  int? _resetDay;
  bool get _expired {
    final reset = _resetDay;
    return reset == null || reset <= _today || reset > _today + 30;
  }

  String _payload(Map<String, int> counts, int reset) =>
      jsonEncode({'enabled': true, 'counts': counts, 'resetDay': reset});

  late Future<void> _tail;
  Future<void> get settled => _tail;
  String get _key =>
      'market.interests.1.${sha256.convert(utf8.encode(_account!))}';

  Future<void> _load() async {
    if (_account == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (!mounted) return;
      if (raw != null) {
        final entry = jsonDecode(raw);
        if (entry is Map &&
            entry['enabled'] == true &&
            entry['counts'] is Map) {
          final reset = entry['resetDay'];
          _resetDay = reset is int ? reset : null;
          if (_expired) {
            _resetDay = _today + 30;
            if (!await prefs.setString(_key, _payload({}, _resetDay!))) {
              throw StateError('Could not reset interests');
            }
            if (mounted) state = const StoreInterests(enabled: true);
            return;
          }
          final counts = <String, int>{};
          for (final key in _groups.values.expand((group) => group)) {
            final n = entry['counts'][key];
            if (n is int && n > 0 && n <= 8) counts[key] = n;
          }
          state = StoreInterests(
            enabled: true,
            counts: Map.unmodifiable(counts),
          );
          return;
        }
      }
      state = const StoreInterests();
    } catch (_) {
      if (mounted) state = const StoreInterests(failed: true);
    }
  }

  Future<void> setEnabled(bool value) => _queue(value);
  Future<void> clear() => _queue(true, clearOnly: true);

  Future<void> visit(BusinessProfile store) {
    if (_account == null ||
        !_eligible(store, _account) ||
        !state.enabled ||
        state.failed ||
        state.loading ||
        state.saving) {
      return Future.value();
    }
    return _queue(true, topic: _topic(store));
  }

  Future<void> _queue(bool enabled, {String? topic, bool clearOnly = false}) {
    if (_account == null) return Future.value();
    return _tail = _tail.then((_) async {
      if (!mounted || ((topic != null || clearOnly) && !state.enabled)) return;
      final previous = state;
      final fresh = topic == null || _expired;
      final reset = fresh ? _today + 30 : _resetDay!;
      final counts = <String, int>{};
      if (topic != null) {
        if (previous.failed || (!fresh && previous.counts[topic] == 8)) return;
        if (!fresh) counts.addAll(previous.counts);
        counts[topic] = (counts[topic] ?? 0) + 1;
      } else {
        state = StoreInterests(
          enabled: previous.enabled,
          counts: previous.counts,
          saving: true,
        );
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        final saved = enabled
            ? await prefs.setString(_key, _payload(counts, reset))
            : await prefs.remove(_key);
        if (!saved) throw StateError('Preference not saved');
        _resetDay = enabled ? reset : null;
        if (mounted) {
          state = StoreInterests(
            enabled: enabled,
            counts: Map.unmodifiable(counts),
          );
        }
      } catch (_) {
        if (mounted) {
          state = StoreInterests(
            enabled: previous.enabled,
            counts: previous.counts,
            failed: true,
          );
        }
      }
    });
  }
}
