import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/security/second_factor.dart';

class FollowNotifier extends StateNotifier<AsyncValue<bool>> {
  final ApiClient _api;
  FollowNotifier(this._api) : super(const AsyncValue.data(false));

  Future<void> checkFollow(String businessProfileId) async {
    final res = await _api.get('/follows/check/$businessProfileId');
    final body = jsonDecode(res.body);
    state = AsyncValue.data(body['isFollowing'] ?? false);
  }

  Future<void> toggle(String businessProfileId) async {
    final current = state.value ?? false;
    state = const AsyncValue.loading();
    try {
      if (current) {
        await _api.delete('/follows/$businessProfileId');
      } else {
        await _api.post('/follows', {'businessProfileId': businessProfileId});
      }
      state = AsyncValue.data(!current);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final followProvider = StateNotifierProvider.autoDispose
    .family<FollowNotifier, AsyncValue<bool>, String>(
      (ref, bizId) => FollowNotifier(ref.watch(apiClientProvider)),
    );

class AdFeedNotifier extends StateNotifier<AsyncValue<List<BusinessAdPost>>> {
  final ApiClient _api;
  AdFeedNotifier(this._api) : super(const AsyncValue.loading());

  Future<void> load() async {
    try {
      final res = await _api.get('/ad-posts/feed?limit=20');
      final body = jsonDecode(res.body);
      final ads =
          (body['ads'] as List?)
              ?.map((e) => BusinessAdPost.fromJson(e))
              .toList() ??
          [];
      state = AsyncValue.data(ads);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final adFeedProvider =
    StateNotifierProvider.autoDispose<
      AdFeedNotifier,
      AsyncValue<List<BusinessAdPost>>
    >((ref) => AdFeedNotifier(ref.watch(apiClientProvider))..load());

class FollowingListNotifier
    extends StateNotifier<AsyncValue<List<Map<String, dynamic>>>> {
  final ApiClient _api;
  FollowingListNotifier(this._api, {bool signedOut = false})
    : _signedOut = signedOut,
      super(signedOut ? const AsyncValue.data([]) : const AsyncValue.loading());
  final bool _signedOut;
  int _revision = 0;

  Future<void> load() async {
    // A follow action can finish after the rail or its account was disposed.
    if (!mounted || _signedOut) return;
    final revision = ++_revision;
    state = const AsyncValue.loading();
    try {
      final res = await _api.get('/follows/following?limit=50');
      if (!mounted || revision != _revision) return;
      final body = jsonDecode(res.body);
      final following =
          (body['following'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      // The REST response spreads the business profile onto each card,
      // while the marketplace rails also accept legacy relationship rows.
      state = AsyncValue.data([
        for (final row in following)
          if (row['businessProfileId'] == null && row['id'] is String)
            {...row, 'businessProfileId': row['id']}
          else
            row,
      ]);
    } catch (e, st) {
      if (mounted && revision == _revision) state = AsyncValue.error(e, st);
    }
  }
}

final followingListProvider =
    StateNotifierProvider.autoDispose<
      FollowingListNotifier,
      AsyncValue<List<Map<String, dynamic>>>
    >((ref) {
      // Replace the notifier at the identity boundary, even while the
      // marketplace stays mounted. A profile refresh keeps the same rail.
      final identity = ref.watch(
        authProvider.select(
          (auth) => (auth.user?.id, auth.status == AuthStatus.unauthenticated),
        ),
      );
      return FollowingListNotifier(
        ref.watch(apiClientProvider),
        signedOut: identity.$2,
      )..load();
    });

// ── Dine-In Tab ─────────────────────────────────────────────────────────────
/// Converts an authoritative payment recovery response into the canonical tab
/// model only when the durable server state proves this tab is CLOSED.
///
/// A socket event or failed POST is never treated as proof of payment. The
/// server's reread is authoritative, which keeps timeout/reconnect recovery
/// safe from false-positive payment UI.
DineInTab? parseRecoveredClosedTab(Map<String, dynamic> body, String tabId) {
  final rawTab = body['tab'];
  if (rawTab is! Map) return null;
  final tab = DineInTab.fromJson(Map<String, dynamic>.from(rawTab));
  if (tab.id != tabId || tab.status != 'CLOSED') return null;
  return tab;
}

class DineInTabNotifier extends StateNotifier<AsyncValue<DineInTab?>> {
  final ApiClient _api;
  final SocketService _socket;
  final String _tabId;
  late final void Function(Map<String, dynamic>) _dineInSocketListener;
  late final void Function(Map<String, dynamic>) _kitchenSocketListener;
  int _loadGeneration = 0;

  DineInTabNotifier(this._api, this._socket, this._tabId)
    : super(const AsyncValue.data(null)) {
    _dineInSocketListener = (payload) {
      if (!mounted) return;
      final eventTabId = payload['tabId']?.toString();
      if (eventTabId == null || eventTabId != _tabId) return;
      // dine_in_item_added { tabId, item }: a line the bill already holds
      // only moves its kitchen state; a new line needs the server's totals.
      final item = payload['item'];
      if (item is Map && item['id'] != null) {
        final id = item['id'].toString();
        final applied = _applyKitchenStates([
          TabKitchenLine(
            tabItemId: id,
            kitchenState: KitchenState.parse(item['kitchenState']),
          ),
        ], keepWhenMissing: true);
        if (applied) return;
      }
      // Socket payloads are convergence signals only. The canonical API fetch
      // remains the source of truth for the current tab state and payment data.
      loadTab(_tabId, quiet: true);
    };
    _kitchenSocketListener = (payload) {
      if (!mounted) return;
      final update = TabKitchenUpdate.fromPayload(payload);
      if (update == null || update.tabId != _tabId) return;
      if (!_applyKitchenStates(update.lines)) loadTab(_tabId, quiet: true);
    };
    _socket.onDineInTabEvent(_dineInSocketListener);
    _socket.onTabKitchenUpdated(_kitchenSocketListener);
  }

  @override
  void dispose() {
    _socket.removeDineInTabEventListener(_dineInSocketListener);
    _socket.removeTabKitchenUpdatedListener(_kitchenSocketListener);
    super.dispose();
  }

  /// Updates the kitchen state of the lines the bill holds, in place.
  /// False when there is no loaded tab or a line is not on it (the caller
  /// refetches). [keepWhenMissing]: an unparsable state leaves the line as is.
  bool _applyKitchenStates(
    List<TabKitchenLine> lines, {
    bool keepWhenMissing = false,
  }) {
    final tab = state.valueOrNull;
    if (tab == null) return false;
    final match = matchKitchenLines(tab.items.map((i) => i.id), lines);
    if (match.hasUnknownLine) return false;
    var changed = false;
    final next = <DineInTabItem>[];
    for (final item in tab.items) {
      final named = match.states.containsKey(item.id);
      final incoming = match.states[item.id];
      if (!named ||
          incoming == item.kitchenState ||
          (keepWhenMissing && incoming == null)) {
        next.add(item);
        continue;
      }
      changed = true;
      next.add(item.withKitchenState(incoming));
    }
    if (changed) state = AsyncValue.data(tab.withItems(next));
    return true;
  }

  /// [quiet]: a live refresh keeps the bill on screen while it reloads and
  /// keeps it if the reload fails (the periodic refresh tries again).
  Future<void> loadTab(String tabId, {bool quiet = false}) async {
    if (!mounted || tabId != _tabId) return;
    final generation = ++_loadGeneration;
    final showLoading = !quiet || state.valueOrNull == null;
    if (showLoading) state = const AsyncValue.loading();
    try {
      final res = await _api.get('/dine-in/tabs/$tabId');
      final body = jsonDecode(res.body);
      if (!mounted || generation != _loadGeneration) return;
      final tab = DineInTab.fromJson(body['tab']);
      if (tab.id != tabId) {
        throw const FormatException('The bill does not match this tab.');
      }
      state = AsyncValue.data(tab);
    } catch (e, st) {
      if (!mounted || generation != _loadGeneration) return;
      if (showLoading) state = AsyncValue.error(e, st);
    }
  }

  Future<DineInTabItem?> addItem(
    String tabId, {
    required String productId,
    Map<String, String> selection = const {},
    int quantity = 1,
    String? note,
    String? presenceSessionId,
  }) async {
    try {
      final res = await _api.post('/dine-in/tabs/$tabId/customer-items', {
        if (presenceSessionId != null) 'presenceSessionId': presenceSessionId,
        'productId': productId,
        'selection': selection,
        'quantity': quantity,
        if (note != null) 'note': note,
      });
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final itemJson = body['item'];
      if (itemJson is! Map) {
        throw const FormatException('Dine-in item response is invalid.');
      }
      await loadTab(tabId);
      return DineInTabItem.fromJson(Map<String, dynamic>.from(itemJson));
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
      return null;
    }
  }

  /// Asks the restaurant for the bill on an open tab. The waiter's screen
  /// shows the table asking; nothing about the money changes. Returns the
  /// server's message when it refuses (the bill is ready, the tab closed).
  Future<String?> requestBill(String tabId) async {
    try {
      await _api.post('/dine-in/tabs/$tabId/request-bill', const {});
      await loadTab(tabId);
      return null;
    } on ApiException catch (e) {
      await loadTab(tabId);
      return e.message;
    } catch (_) {
      return 'Could not ask for the bill. Please ask your waiter.';
    }
  }

  /// Pays the tab from the wallet. The route requires a second factor
  /// (require2FA): [secondFactor] carries the password or authenticator code.
  /// A challenge or a refused factor restores the tab and rethrows, so the
  /// caller's prompt can ask again; nothing was paid.
  Future<void> payTab(
    String tabId, {
    double? tip,
    SecondFactor? secondFactor,
  }) async {
    if (!mounted || tabId != _tabId) return;
    final before = state;
    state = const AsyncValue.loading();
    try {
      await _api.post('/dine-in/tabs/$tabId/pay', {
        if (tip != null) 'tipUsdc': tip,
        ...?secondFactor?.toWire(),
      });
      await loadTab(tabId);
    } catch (error, stackTrace) {
      if (secondFactorChallenge(error) != null ||
          isSecondFactorRefused(error)) {
        if (mounted) state = before;
        rethrow;
      }
      // A payment response can be lost after the server commits. Re-read the
      // durable tab once before reporting failure so a CLOSED/paid tab is not
      // presented to the customer as an unsuccessful payment.
      try {
        final res = await _api.get('/dine-in/tabs/$tabId');
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final latest = parseRecoveredClosedTab(body, _tabId);
        if (latest != null) {
          if (mounted) state = AsyncValue.data(latest);
          return;
        }
      } catch (_) {
        // Preserve the original failure when the authoritative recovery read
        // is also unavailable; the existing timer/socket refresh can converge
        // the screen later.
      }
      if (mounted) state = AsyncValue.error(error, stackTrace);
      rethrow;
    }
  }
}

/// The customer's table tabs still in play: OPEN (eating, running total) and
/// FINALIZED (the bill is ready to pay). GET /dine-in/my-tabs?set=active.
final myDineInTabsProvider = FutureProvider.autoDispose<List<DineInTab>>((
  ref,
) async {
  final res = await ref
      .read(apiClientProvider)
      .get('/dine-in/my-tabs?set=active');
  final body = jsonDecode(res.body);
  final list = body is Map ? body['tabs'] : null;
  if (list is! List) return const [];
  return list
      .whereType<Map>()
      .map((e) => DineInTab.fromJson(Map<String, dynamic>.from(e)))
      .toList();
});

final dineInTabProvider = StateNotifierProvider.autoDispose
    .family<DineInTabNotifier, AsyncValue<DineInTab?>, String>(
      (ref, tabId) => DineInTabNotifier(
        ref.watch(apiClientProvider),
        ref.watch(socketServiceProvider),
        tabId,
      )..loadTab(tabId),
    );

class ShowcaseNotifier
    extends StateNotifier<AsyncValue<List<BusinessShowcase>>> {
  final ApiClient _api;
  ShowcaseNotifier(this._api) : super(const AsyncValue.loading());

  Future<void> load(String businessProfileId) async {
    try {
      final res = await _api.get('/showcases/$businessProfileId');
      final body = jsonDecode(res.body);
      final items =
          (body['items'] as List?)
              ?.map((e) => BusinessShowcase.fromJson(e))
              .toList() ??
          [];
      state = AsyncValue.data(items);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final showcaseProvider = StateNotifierProvider.autoDispose
    .family<ShowcaseNotifier, AsyncValue<List<BusinessShowcase>>, String>(
      (ref, bizId) =>
          ShowcaseNotifier(ref.watch(apiClientProvider))..load(bizId),
    );
