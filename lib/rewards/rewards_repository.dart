// =============================================================================
// AZAMAN — STORE REWARDS: THE REPOSITORY SEAM
//
// Every network call the Rewards screens make goes through
// [StoreRewardsRepository]. The screens know three honest failures and no
// others:
//
//   * [RewardsNotAvailable] — the server side is not there yet (the tables are
//     not installed, answer 503 NOT_INSTALLED, or the route does not exist);
//   * [RewardsOffline]      — the phone could not reach Azaman;
//   * [RewardsRefused]      — the server answered and said no, with its words.
//
// The HTTP implementation talks to /store-rewards/me/*. Tests use a fake with
// the same shapes.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/services/api_client.dart';

sealed class RewardsFailure implements Exception {
  const RewardsFailure();
}

/// The server side of rewards is not available yet.
class RewardsNotAvailable extends RewardsFailure {
  const RewardsNotAvailable();
  @override
  String toString() => 'RewardsNotAvailable';
}

/// The phone could not reach the server.
class RewardsOffline extends RewardsFailure {
  const RewardsOffline();
  @override
  String toString() => 'RewardsOffline';
}

/// The server answered and refused, or sent something unreadable.
class RewardsRefused extends RewardsFailure {
  const RewardsRefused(this.message, {this.code, this.statusCode});
  final String message;
  final String? code;
  final int? statusCode;
  @override
  String toString() => 'RewardsRefused($statusCode $code $message)';
}

abstract class StoreRewardsRepository {
  /// Stores where the member can earn, with their progress.
  Future<List<StoreProgress>> stores();

  /// The member's vouchers: available, used, expired and cancelled.
  Future<List<Voucher>> grants();

  /// Asks the server for a fresh redemption code for one available voucher.
  Future<VoucherCode> requestCode(String grantId);

  /// This week's draw at one store, for this member only.
  Future<DrawStatus> draw(String businessProfileId);

  Future<RewardPreferences> preferences();

  /// Saves "name me in draws". Returns what the server now holds.
  Future<RewardPreferences> setNameInDraw(bool value);
}

class HttpStoreRewardsRepository implements StoreRewardsRepository {
  HttpStoreRewardsRepository(this._client);

  final ApiClient _client;

  static const String _base = '/store-rewards/me';

  /// Runs [call], turns a transport problem into [RewardsOffline] and an HTTP
  /// refusal into the matching failure, and returns the decoded JSON body.
  Future<Map<String, dynamic>> _json(
    Future<dynamic> Function() call, {
    bool missingRouteMeansNotAvailable = true,
  }) async {
    final dynamic res;
    try {
      res = await call();
    } on ApiException catch (e) {
      final status = e.statusCode;
      final code = e.code;
      if (status == 503 || status == 501 || code == 'NOT_INSTALLED') {
        throw const RewardsNotAvailable();
      }
      // A 404 with no code is the route itself missing (server not deployed),
      // not "that voucher does not exist" (which has a code).
      if (status == 404 && code == null && missingRouteMeansNotAvailable) {
        throw const RewardsNotAvailable();
      }
      throw RewardsRefused(e.message, code: code, statusCode: status);
    } on Exception {
      throw const RewardsOffline();
    }
    try {
      final decoded = jsonDecode(res.body as String);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // fall through
    }
    throw const RewardsRefused('Azaman sent something we could not read.');
  }

  @override
  Future<List<StoreProgress>> stores() async {
    final body = await _json(() => _client.get('$_base/stores'));
    final list = body['stores'];
    if (list is! List) return const <StoreProgress>[];
    return [
      for (final s in list)
        if (StoreProgress.fromJson(s) case final p?) p,
    ];
  }

  @override
  Future<List<Voucher>> grants() async {
    final body = await _json(() => _client.get('$_base/grants'));
    final list = body['grants'];
    if (list is! List) return const <Voucher>[];
    return [
      for (final g in list)
        if (Voucher.fromJson(g) case final v?) v,
    ];
  }

  @override
  Future<VoucherCode> requestCode(String grantId) async {
    final body = await _json(
      () => _client.post(
        '$_base/grants/${Uri.encodeComponent(grantId)}/code',
        const <String, dynamic>{},
      ),
      missingRouteMeansNotAvailable: false,
    );
    final code = VoucherCode.fromJson(body);
    if (code == null) {
      throw const RewardsRefused('Azaman did not send a code. Try again.');
    }
    return code;
  }

  @override
  Future<DrawStatus> draw(String businessProfileId) async {
    final body = await _json(
      () => _client.get(
        '/store-rewards/me/stores/${Uri.encodeComponent(businessProfileId)}'
        '/draw',
      ),
    );
    return DrawStatus.fromJson(body['draw']);
  }

  @override
  Future<RewardPreferences> preferences() async {
    final body = await _json(() => _client.get('$_base/preferences'));
    return RewardPreferences.fromJson(body['preferences']);
  }

  @override
  Future<RewardPreferences> setNameInDraw(bool value) async {
    final body = await _json(
      () => _client.put('$_base/preferences', <String, dynamic>{
        'nameInDraw': value,
      }),
    );
    return RewardPreferences.fromJson(body['preferences']);
  }
}

final storeRewardsRepositoryProvider = Provider<StoreRewardsRepository>(
  (ref) => HttpStoreRewardsRepository(ref.watch(apiClientProvider)),
);

/// Stores and progress. Refreshed by invalidating.
final rewardsStoresProvider = FutureProvider.autoDispose<List<StoreProgress>>(
  (ref) => ref.watch(storeRewardsRepositoryProvider).stores(),
);

/// The vouchers wallet.
final rewardsVouchersProvider = FutureProvider.autoDispose<List<Voucher>>(
  (ref) => ref.watch(storeRewardsRepositoryProvider).grants(),
);

/// One store's draw status.
final rewardsDrawProvider = FutureProvider.autoDispose
    .family<DrawStatus, String>(
      (ref, businessId) =>
          ref.watch(storeRewardsRepositoryProvider).draw(businessId),
    );

/// The member's reward preferences.
final rewardsPreferencesProvider =
    FutureProvider.autoDispose<RewardPreferences>(
      (ref) => ref.watch(storeRewardsRepositoryProvider).preferences(),
    );
