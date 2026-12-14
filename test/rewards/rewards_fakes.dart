import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_repository.dart';

import 'rewards_fixtures.dart';

/// A repository with scripted answers. Every list is built from the exact
/// server JSON via the real models.
class FakeRewardsRepository implements StoreRewardsRepository {
  FakeRewardsRepository({
    this.storesJson,
    this.grantsJson,
    this.drawsJson = const {},
    this.storesError,
    this.grantsError,
    this.codeError,
    this.codeResult,
    RewardPreferences? prefs,
    this.prefsError,
    this.drawError,
    this.quoteJson,
    this.appliedJson,
    this.releasedJson,
    this.quoteError,
    this.applyError,
    this.releaseError,
  }) : prefs =
           prefs ?? const RewardPreferences(nameInDraw: false, notify: true);

  List<Map<String, dynamic>>? storesJson;
  List<Map<String, dynamic>>? grantsJson;
  Map<String, Map<String, dynamic>> drawsJson;
  Object? storesError;
  Object? grantsError;
  Object? codeError;
  Object? drawError;
  Object? prefsError;

  /// The server's `quote`, `applied` and `released` objects (or errors).
  Map<String, dynamic>? quoteJson;
  Map<String, dynamic>? appliedJson;
  Map<String, dynamic>? releasedJson;
  Object? quoteError;
  Object? applyError;
  Object? releaseError;
  final List<String> quoteCalls = [];
  final List<({String grantId, String orderId, String key})> applyCalls = [];
  final List<({String grantId, String key})> releaseCalls = [];
  VoucherCode? codeResult;
  RewardPreferences prefs;

  int codeCalls = 0;
  final List<String> codeFor = [];
  final List<bool> setNameCalls = [];

  @override
  Future<List<StoreProgress>> stores() async {
    if (storesError != null) throw storesError!;
    return [
      for (final j in storesJson ?? const <Map<String, dynamic>>[])
        StoreProgress.fromJson(j)!,
    ];
  }

  @override
  Future<List<Voucher>> grants() async {
    if (grantsError != null) throw grantsError!;
    return [
      for (final j in grantsJson ?? const <Map<String, dynamic>>[])
        Voucher.fromJson(j)!,
    ];
  }

  @override
  Future<VoucherCode> requestCode(String grantId) async {
    codeCalls++;
    codeFor.add(grantId);
    if (codeError != null) throw codeError!;
    return codeResult ??
        VoucherCode(
          grantId: grantId,
          code: 'ABCD2345',
          codeExpiresAt: DateTime.now().add(const Duration(minutes: 10)),
        );
  }

  @override
  Future<VoucherQuote> quote(String grantId, String orderId) async {
    quoteCalls.add('$grantId|$orderId');
    if (quoteError != null) throw quoteError!;
    return VoucherQuote.fromJson(quoteJson)!;
  }

  @override
  Future<VoucherApplied> applyToOrder(
    String grantId,
    String orderId, {
    required String idempotencyKey,
  }) async {
    applyCalls.add((grantId: grantId, orderId: orderId, key: idempotencyKey));
    if (applyError != null) throw applyError!;
    return VoucherApplied.fromJson(appliedJson)!;
  }

  @override
  Future<VoucherReleased> releaseFromOrder(
    String grantId, {
    required String idempotencyKey,
  }) async {
    releaseCalls.add((grantId: grantId, key: idempotencyKey));
    if (releaseError != null) throw releaseError!;
    return VoucherReleased.fromJson(releasedJson)!;
  }

  @override
  Future<DrawStatus> draw(String businessProfileId) async {
    if (drawError != null) throw drawError!;
    final j = drawsJson[businessProfileId];
    return DrawStatus.fromJson(j ?? drawJson(active: false));
  }

  @override
  Future<RewardPreferences> preferences() async {
    if (prefsError != null) throw prefsError!;
    return prefs;
  }

  @override
  Future<RewardPreferences> setNameInDraw(bool value) async {
    setNameCalls.add(value);
    prefs = RewardPreferences(nameInDraw: value, notify: prefs.notify);
    return prefs;
  }
}
