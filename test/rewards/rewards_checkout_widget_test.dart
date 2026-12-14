// Vouchers at checkout, against a stand-in server that answers with the exact
// response shapes of the backend (list, quote, apply, release and every named
// refusal). The stand-in does the discount sums, as the real server does; the
// app only shows what it is told and never works a discount out.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_conflict_exception.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';
import 'package:azaman/widgets/rive/az_rive_loaders.dart';
import 'package:azaman/widgets/security/second_factor.dart';

import '../support/money_access_test_support.dart';
import 'rewards_checkout_fixtures.dart';
import 'rewards_fixtures.dart';

String _money(int pesewas) =>
    '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

/// The backend, in miniature: one unpaid cedi order of GHS 100.00 with a
/// 1% escrow fee, and one 20%-off voucher.
class StandInServer extends ApiClient {
  int amountP = 10000;
  bool applied = false;
  int discountP = 0;
  final Set<String> usedKeys = {};
  final List<String> applyKeys = [];
  final List<String> releaseKeys = [];
  final List<String> calls = [];

  /// The next apply (or release) answers with this, once.
  ApiException? nextApplyError;
  ApiException? nextReleaseError;
  ApiException? quoteError;
  ApiException? grantsError;
  Completer<void>? applyGate;

  /// When set, the voucher on offer is for another store / is used.
  List<Map<String, dynamic>>? grantsOverride;

  int get feeP => (amountP / 100).round();
  String get amount => _money(amountP);
  String get fee => _money(feeP);

  Map<String, dynamic> orderJson() => {
    'id': 'ord-1',
    'orderRef': 'ORD-1A2B',
    'status': 'AWAITING_PAYMENT',
    'currency': 'GHS',
    'amountGhs': amount,
    'items': [
      {'id': 'i-1'},
      {'id': 'i-2'},
    ],
    'businessProfile': {'id': 'biz1', 'businessName': 'Kofi Kitchen'},
    'escrow': {
      'id': 'esc-1',
      'status': 'DRAFT',
      'currency': 'GHS',
      'amountGhs': amount,
      'feeGhs': fee,
      'expiresAt': DateTime.now()
          .add(const Duration(hours: 20))
          .toIso8601String(),
    },
  };

  http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
      http.Response(jsonEncode({'success': true, ...body}), status);

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('GET $endpoint');
    if (endpoint == '/store-rewards/me/grants') {
      if (grantsError != null) throw grantsError!;
      return _json({
        'grants':
            grantsOverride ??
            [
              {...voucherJson(), if (applied) 'appliedOrderId': 'ord-1'},
            ],
      });
    }
    if (endpoint.startsWith('/store-rewards/me/grants/g1/quote')) {
      if (quoteError != null) throw quoteError!;
      if (applied) {
        return _json({
          'quote': quoteJson(
            applicable: false,
            reason: 'ALREADY_APPLIED',
            applied: true,
            orderTotal: _money(amountP + discountP),
            discount: _money(discountP),
            totalAfter: amount,
          ),
        });
      }
      return _json({
        'quote': quoteJson(
          orderTotal: amount,
          discount: _money(amountP ~/ 5),
          totalAfter: _money(amountP - amountP ~/ 5),
        ),
      });
    }
    throw StateError('unexpected GET $endpoint');
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    calls.add('POST $endpoint');
    if (endpoint != '/store-rewards/me/grants/g1/apply') {
      throw StateError('unexpected POST $endpoint');
    }
    applyKeys.add(idempotencyKey ?? '');
    if (applyGate != null) await applyGate!.future;
    final err = nextApplyError;
    if (err != null) {
      nextApplyError = null;
      throw err;
    }
    // The server's rule: a key is single-use, even after a release.
    if (!usedKeys.add(idempotencyKey ?? '')) {
      throw ApiException(
        message: 'That Idempotency-Key was already used.',
        statusCode: 409,
        code: 'IDEMPOTENCY_KEY_REUSED',
      );
    }
    discountP = amountP ~/ 5;
    final before = amountP;
    amountP -= discountP;
    applied = true;
    return _json({
      'applied': appliedJson(
        discount: _money(discountP),
        before: _money(before),
        total: amount,
        fee: fee,
      ),
    }, 201);
  }

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('DELETE $endpoint');
    releaseKeys.add(headers?['Idempotency-Key'] ?? '');
    final err = nextReleaseError;
    if (err != null) {
      nextReleaseError = null;
      throw err;
    }
    amountP += discountP;
    discountP = 0;
    applied = false;
    return _json({'released': releasedJson(total: amount, fee: fee)});
  }
}

class StandInStorefront extends StorefrontService {
  StandInStorefront(this.server);
  final StandInServer server;
  final List<String> funded = [];

  /// The price moves under the buyer once, as the pay is made.
  bool priceMovesOnce = false;
  bool orderReadFails = false;

  @override
  Future<Map<String, dynamic>> getOrderDetail(String orderId) async {
    if (orderReadFails) throw ApiException(message: 'down', statusCode: 500);
    return {'order': server.orderJson()};
  }

  @override
  Future<void> fundEscrow({
    required String escrowId,
    String? totpToken,
    String? password,
  }) async {
    if (priceMovesOnce) {
      priceMovesOnce = false;
      // Someone else's tap changed the order: GHS 90.00 now.
      server.amountP = 9000;
      throw const StorefrontConflictException(
        message: 'The price of this order changed.',
        code: 'ESCROW_PRICE_CHANGED',
      );
    }
    funded.add('${server.amount}+${server.fee}');
  }
}

Future<SecondFactor?> _askCode({
  required SecondFactorKind kind,
  String? errorText,
}) async => const SecondFactor.authenticator('123456');

void main() {
  late StandInServer server;
  late StandInStorefront storefront;
  late List<StoreOrderPayment> changes;

  setUp(() {
    server = StandInServer();
    storefront = StandInStorefront(server);
    changes = [];
    AzRiveLoaders.debugUseRive = false;
  });

  tearDown(() {
    AzRiveLoaders.debugUseRive = null;
    AzRiveLoaders.debugReset();
  });

  StoreOrderPayment payment() => StoreOrderPayment.fromOrder(
    server.orderJson(),
    storeName: 'Kofi Kitchen',
  )!;

  Future<void> pumpSheet(
    WidgetTester tester, {
    bool flag = true,
    double textScale = 1,
    StoreOrderPayment? withPayment,
  }) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unlockedMoneyAccess(),
          storeRewardsRepositoryProvider.overrideWithValue(
            HttpStoreRewardsRepository(server),
          ),
          storefrontServiceProvider.overrideWithValue(storefront),
          labEnabledProvider(LabIds.storeRewards).overrideWithValue(flag),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: StoreOrderPaySummary(
              payment: withPayment ?? payment(),
              onPaymentChanged: changes.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  String ghs(String v) => AzMoney.ghsExact(v)!;

  Future<void> openQuote(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-g1')));
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  final successMark = find.byKey(const ValueKey('az-rive-result-success'));
  final failMark = find.byKey(const ValueKey('az-rive-result-fail'));
  final payButton = find.byKey(const ValueKey('store-pay-confirm'));

  testWidgets('flag off: no vouchers and no voucher request at all', (
    tester,
  ) async {
    await pumpSheet(tester, flag: false);
    expect(find.byKey(const ValueKey('checkout-vouchers')), findsNothing);
    expect(server.calls, isEmpty);
  });

  testWidgets('flag on: only this store\'s usable vouchers are listed', (
    tester,
  ) async {
    server.grantsOverride = [
      voucherJson(),
      voucherJson(id: 'g2', status: 'REDEEMED'),
      voucherJson(id: 'g3', status: 'EXPIRED'),
      {...voucherJson(id: 'g4'), 'businessProfileId': 'other-store'},
      {...voucherJson(id: 'g5'), 'appliedOrderId': 'some-other-order'},
    ];
    await pumpSheet(tester);
    expect(find.text('Vouchers for Kofi Kitchen'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkout-voucher-g1')), findsOneWidget);
    for (final id in ['g2', 'g3', 'g4', 'g5']) {
      expect(find.byKey(ValueKey('checkout-voucher-$id')), findsNothing);
    }
    expect(find.textContaining('USDC'), findsNothing);
  });

  testWidgets('a store with no usable voucher shows nothing', (tester) async {
    server.grantsOverride = [voucherJson(status: 'EXPIRED')];
    await pumpSheet(tester);
    expect(find.byKey(const ValueKey('checkout-vouchers')), findsNothing);
  });

  testWidgets('rewards not installed yet: the section stays out of the way', (
    tester,
  ) async {
    server.grantsError = ApiException(
      message: 'Store rewards are not available yet.',
      statusCode: 503,
      code: 'NOT_INSTALLED',
    );
    await pumpSheet(tester);
    expect(find.byKey(const ValueKey('checkout-vouchers')), findsNothing);
    expect(payButton, findsOneWidget);
  });

  testWidgets('tapping a voucher shows the server quote and applies nothing', (
    tester,
  ) async {
    await pumpSheet(tester);
    await openQuote(tester);
    expect(find.text('−${ghs('20.00')}'), findsOneWidget);
    expect(find.text(ghs('80.00')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('checkout-voucher-apply-g1')),
      findsOneWidget,
    );
    // Nothing was applied and the payable total did not move.
    expect(server.applyKeys, isEmpty);
    expect(find.text('Pay ${ghs('101.00')}'), findsOneWidget);
    expect(successMark, findsNothing);
    expect(changes, isEmpty);
  });

  testWidgets('an unknown quote figure reads "—", never 0', (tester) async {
    // The server could not work the figures out.
    server = _NullFigureServer();
    storefront = StandInStorefront(server);
    await pumpSheet(tester);
    await openQuote(tester);
    expect(find.text('—'), findsWidgets);
    expect(find.text(ghs('0.00')), findsNothing);
    expect(find.text('−${ghs('0.00')}'), findsNothing);
    final apply = tester.widget<FilledButton>(
      find.byKey(const ValueKey('checkout-voucher-apply-g1')),
    );
    expect(apply.onPressed, isNull);
  });

  testWidgets('the discounted total shows only after the server confirms', (
    tester,
  ) async {
    server.applyGate = Completer<void>();
    await pumpSheet(tester);
    await openQuote(tester);
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
    await tester.pump();
    // The request is out; the server has not answered.
    expect(server.applyKeys, hasLength(1));
    expect(find.text('Pay ${ghs('101.00')}'), findsOneWidget);
    expect(find.text('Pay ${ghs('80.80')}'), findsNothing);
    expect(
      find.byKey(const ValueKey('checkout-voucher-applied-g1')),
      findsNothing,
    );
    expect(successMark, findsNothing);
    expect(changes, isEmpty);

    server.applyGate!.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Pay ${ghs('80.80')}'), findsOneWidget);
    expect(find.textContaining('Applied'), findsOneWidget);
    expect(find.text('Applied · ${ghs('20.00')} off'), findsOneWidget);
    expect(successMark, findsOneWidget);
    expect(changes.single.totalGhs, '80.80');
    expect(tester.widget<FilledButton>(payButton).onPressed, isNotNull);
    await settle(tester);
  });

  testWidgets('remove calls release with its own key and restores the total', (
    tester,
  ) async {
    await pumpSheet(tester);
    await openQuote(tester);
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
    await settle(tester);
    expect(find.text('Pay ${ghs('80.80')}'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('checkout-voucher-remove-g1')));
    await settle(tester);
    expect(server.releaseKeys, hasLength(1));
    expect(server.releaseKeys.single, isNot(server.applyKeys.single));
    expect(find.text('Pay ${ghs('101.00')}'), findsOneWidget);
    expect(find.textContaining('Applied'), findsNothing);
    expect(changes.last.totalGhs, '101.00');
  });

  testWidgets('apply, remove, apply again: three actions, three fresh keys', (
    tester,
  ) async {
    await pumpSheet(tester);
    await openQuote(tester);
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-remove-g1')));
    await settle(tester);
    await openQuote(tester);
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
    await settle(tester);
    final keys = [...server.applyKeys, ...server.releaseKeys];
    expect(keys.toSet(), hasLength(3));
    // The stand-in refuses a repeated key, and nothing was refused.
    expect(find.text('Pay ${ghs('80.80')}'), findsOneWidget);
    expect(find.textContaining('already used'), findsNothing);
  });

  group('named refusals', () {
    Future<void> refusal(
      WidgetTester tester,
      ApiException error,
      String words,
    ) async {
      await pumpSheet(tester);
      await openQuote(tester);
      server.nextApplyError = error;
      await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('checkout-vouchers-message')),
        findsOneWidget,
      );
      expect(find.textContaining(words), findsOneWidget);
      expect(find.textContaining('USDC'), findsNothing);
      expect(failMark, findsOneWidget);
      expect(successMark, findsNothing);
      await settle(tester);
    }

    ApiException e(String code, [String m = 'server words', int s = 409]) =>
        ApiException(message: m, statusCode: s, code: code);

    testWidgets('IDEMPOTENCY_KEY_REUSED', (tester) async {
      await refusal(tester, e('IDEMPOTENCY_KEY_REUSED'), 'already used');
      expect(find.text('Pay ${ghs('101.00')}'), findsOneWidget);
    });

    testWidgets('ORDER_HAS_VOUCHER', (tester) async {
      await refusal(tester, e('ORDER_HAS_VOUCHER'), 'already has a voucher');
    });

    testWidgets('VOUCHER_EXPIRED', (tester) async {
      await refusal(tester, e('VOUCHER_EXPIRED'), 'has expired');
    });

    testWidgets('VOUCHER_REDEEMED (used)', (tester) async {
      await refusal(tester, e('VOUCHER_REDEEMED'), 'already been used');
    });

    testWidgets('VOUCHER_REVOKED', (tester) async {
      await refusal(tester, e('VOUCHER_REVOKED'), 'cancelled this voucher');
    });

    testWidgets('REWARDS_DISABLED (kill switch)', (tester) async {
      await refusal(tester, e('REWARDS_DISABLED'), 'switched off');
    });

    testWidgets('503 is "not available yet"', (tester) async {
      await refusal(
        tester,
        e('NOT_INSTALLED', 'Store rewards are not available yet.', 503),
        'not available yet',
      );
    });

    testWidgets('ORDER_PRICE_CHANGED: re-read, new total shown, not stale', (
      tester,
    ) async {
      // The order moved on the server (GHS 90.00) before the tap landed.
      server.amountP = 9000;
      await refusal(
        tester,
        e('ORDER_PRICE_CHANGED'),
        'price of this order changed',
      );
      expect(find.text('Pay ${ghs('90.90')}'), findsOneWidget);
      expect(find.text('Pay ${ghs('101.00')}'), findsNothing);
      expect(changes.last.totalGhs, '90.90');
    });

    testWidgets('ESCROW_PRICE_CHANGED: re-read, new total shown, not stale', (
      tester,
    ) async {
      server.amountP = 9000;
      await refusal(
        tester,
        e('ESCROW_PRICE_CHANGED'),
        'price of this order changed',
      );
      expect(find.text('Pay ${ghs('90.90')}'), findsOneWidget);
    });
  });

  testWidgets('a lost connection says nothing was confirmed and re-reads', (
    tester,
  ) async {
    // A server that drops the first apply (the phone lost its connection).
    server = _OfflineOnce(server);
    storefront = StandInStorefront(server);
    await pumpSheet(tester);
    await openQuote(tester);
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No connection'), findsOneWidget);
    expect(find.textContaining('Applied'), findsNothing);
    expect(successMark, findsNothing);
    await settle(tester);
  });

  testWidgets('the minimum payable of GHS 1.00 is said plainly', (
    tester,
  ) async {
    final floor = _FloorServer();
    server = floor;
    storefront = StandInStorefront(floor);
    await pumpSheet(tester);
    await openQuote(tester);
    expect(
      find.byKey(const ValueKey('checkout-quote-minimum')),
      findsOneWidget,
    );
    expect(find.textContaining('at least GH₵ 1.00'), findsOneWidget);
  });

  testWidgets('a quote the server refuses is said in words, with Try again', (
    tester,
  ) async {
    server.quoteError = ApiException(
      message: 'This voucher is expired.',
      statusCode: 409,
      code: 'VOUCHER_EXPIRED',
    );
    await pumpSheet(tester);
    await openQuote(tester);
    expect(find.text('This voucher has expired.'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkout-quote-retry')), findsOneWidget);
  });

  testWidgets('a voucher already on the order shows what it takes off', (
    tester,
  ) async {
    // Applied on an earlier visit: the order total is already discounted.
    server.applied = true;
    server.discountP = 2000;
    server.amountP = 8000;
    await pumpSheet(tester);
    await tester.pump();
    expect(find.text('Applied · ${ghs('20.00')} off'), findsOneWidget);
    expect(find.text('Pay ${ghs('80.80')}'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('checkout-voucher-remove-g1')),
      findsOneWidget,
    );
  });

  testWidgets('large text and 48dp targets', (tester) async {
    await pumpSheet(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    final row = tester.getSize(
      find.byKey(const ValueKey('checkout-voucher-g1')),
    );
    expect(row.height, greaterThanOrEqualTo(48));
    await openQuote(tester);
    expect(tester.takeException(), isNull);
    final apply = tester.getSize(
      find.byKey(const ValueKey('checkout-voucher-apply-g1')),
    );
    expect(apply.height, greaterThanOrEqualTo(48));
    await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
    await settle(tester);
    final remove = tester.getSize(
      find.byKey(const ValueKey('checkout-voucher-remove-g1')),
    );
    expect(remove.height, greaterThanOrEqualTo(48));
    expect(remove.width, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  group('paying', () {
    Future<void> openPay(
      WidgetTester tester,
      Future<StorePayResult> Function(BuildContext, WidgetRef) go,
      void Function(StorePayResult) done,
    ) async {
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            unlockedMoneyAccess(),
            storeRewardsRepositoryProvider.overrideWithValue(
              HttpStoreRewardsRepository(server),
            ),
            storefrontServiceProvider.overrideWithValue(storefront),
            labEnabledProvider(LabIds.storeRewards).overrideWithValue(true),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  key: const ValueKey('open-pay'),
                  onPressed: () async => done(await go(context, ref)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-pay')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    testWidgets('the pay button funds the server\'s current total', (
      tester,
    ) async {
      StorePayResult? result;
      await openPay(
        tester,
        (context, ref) => payStoreOrder(context, ref, payment(), ask: _askCode),
        (r) => result = r,
      );
      await tester.tap(find.byKey(const ValueKey('checkout-voucher-g1')));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('checkout-voucher-apply-g1')));
      await settle(tester);
      await tester.tap(payButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(result, StorePayResult.paid);
      // The escrow funded is the server's discounted one.
      expect(storefront.funded, ['80.00+0.80']);
    });

    testWidgets(
      'ESCROW_PRICE_CHANGED while paying: nothing charged, new total shown, '
      'then paid at the new price',
      (tester) async {
        storefront.priceMovesOnce = true;
        StorePayResult? result;
        await openPay(
          tester,
          (context, ref) =>
              payStoreOrder(context, ref, payment(), ask: _askCode),
          (r) => result = r,
        );
        await tester.tap(payButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // The sheet is back with the re-read total and a calm notice.
        expect(result, isNull);
        expect(storefront.funded, isEmpty);
        expect(find.byKey(const ValueKey('store-pay-notice')), findsOneWidget);
        expect(find.text('Pay ${ghs('90.90')}'), findsOneWidget);
        expect(find.text('Pay ${ghs('101.00')}'), findsNothing);

        await tester.tap(payButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(result, StorePayResult.paid);
        expect(storefront.funded, ['90.00+0.90']);
      },
    );

    testWidgets('a price change that cannot be re-read pays nothing', (
      tester,
    ) async {
      storefront.priceMovesOnce = true;
      storefront.orderReadFails = true;
      StorePayResult? result;
      await openPay(
        tester,
        (context, ref) => payStoreOrder(context, ref, payment(), ask: _askCode),
        (r) => result = r,
      );
      await tester.tap(payButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(result, StorePayResult.notPaid);
      expect(storefront.funded, isEmpty);
    });
  });
}

/// A server whose quote has no figures (it could not work them out).
class _NullFigureServer extends StandInServer {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint.startsWith('/store-rewards/me/grants/g1/quote')) {
      return _json({
        'quote': quoteJson(
          applicable: false,
          reason: 'AT_THE_TILL',
          orderTotal: null,
          discount: null,
          totalAfter: null,
        ),
      });
    }
    return super.get(endpoint, headers: headers, requireAuth: requireAuth);
  }
}

/// A server whose quote lands on the GHS 1.00 minimum payable.
class _FloorServer extends StandInServer {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint.startsWith('/store-rewards/me/grants/g1/quote')) {
      return _json({
        'quote': quoteJson(
          orderTotal: '100.00',
          discount: '99.00',
          totalAfter: '1.00',
        ),
      });
    }
    return super.get(endpoint, headers: headers, requireAuth: requireAuth);
  }
}

/// A server that drops the first apply (the phone lost its connection).
class _OfflineOnce extends StandInServer {
  _OfflineOnce(StandInServer from) {
    amountP = from.amountP;
  }
  bool _dropped = false;

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (!_dropped) {
      _dropped = true;
      throw const FormatException('lost');
    }
    return super.post(
      endpoint,
      body,
      headers: headers,
      requireAuth: requireAuth,
      idempotencyKey: idempotencyKey,
    );
  }
}
