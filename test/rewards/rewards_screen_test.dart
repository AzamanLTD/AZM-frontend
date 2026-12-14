// The Rewards screen: store progress cards, the vouchers wallet, the redeem
// code, and the honest states (not available yet, offline, empty, failed).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/rewards/rewards_screen.dart';
import 'package:azaman/rewards/rewards_text.dart';
import 'package:azaman/rewards/voucher_code_screen.dart';
import 'package:azaman/visual/az_tier.dart';

import 'rewards_fakes.dart';
import 'rewards_fixtures.dart';

class _FixedTier extends AzTierController {
  _FixedTier(this.choice);
  final AzTierOverride choice;
  @override
  AzTierState build() => AzTierState(override: choice, loaded: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<ThemeProvider> theme() async {
    final p = ThemeProvider();
    var guard = 0;
    while (!p.isLoaded && guard++ < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return p;
  }

  Widget harness(
    ThemeProvider tp,
    FakeRewardsRepository repo, {
    Widget home = const RewardsScreen(),
    double textScale = 1,
    bool reduceMotion = false,
    AzTierOverride tier = AzTierOverride.still,
  }) => ProviderScope(
    overrides: [
      themeProvider.overrideWith((ref) => tp),
      storeRewardsRepositoryProvider.overrideWithValue(repo),
      azTierControllerProvider.overrideWith(() => _FixedTier(tier)),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: home,
    ),
  );

  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
  }

  Future<void> openVouchers(WidgetTester t) async {
    await t.tap(find.text('Vouchers'));
    await settle(t);
  }

  group('stores tab', () {
    testWidgets('shows progress in plain words, streak and counts', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [
          storeJson(rules: [orderRule()]),
        ],
        grantsJson: [voucherJson()],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);

      expect(find.text('Kofi Kitchen'), findsOneWidget);
      expect(find.text('2 more orders to Free coffee'), findsOneWidget);
      expect(find.text('3 of 5 orders'), findsOneWidget);
      expect(find.text('7 orders counted'), findsOneWidget);
      expect(find.text('1 voucher ready'), findsOneWidget);
      expect(find.text('1 voucher ready to use'), findsOneWidget);
    });

    testWidgets('a streak the server sent is shown, and leads when closest', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [
          storeJson(rules: [orderRule(), streakRule()]),
        ],
        grantsJson: [],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.text('3-week streak'), findsOneWidget);
      expect(find.text('1 more week in a row to Date night'), findsOneWidget);
    });

    testWidgets('unknown values read dashes, never 0', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [
          storeJson(orderCount: null, vouchersAvailable: null, rules: []),
        ],
        grantsJson: [],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);

      expect(find.text('Orders $kUnknown'), findsOneWidget);
      expect(find.text('Vouchers $kUnknown'), findsOneWidget);
      expect(find.byKey(const ValueKey('store-headline')), findsOneWidget);
      expect(
        (t.widget(find.byKey(const ValueKey('store-headline'))) as Text).data,
        kUnknown,
      );
      expect(find.textContaining('0 orders'), findsNothing);
    });

    testWidgets('a paused store and an excluded account are said plainly', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [
          storeJson(id: 'a', name: 'Paused Place', state: 'PAUSED'),
          storeJson(id: 'b', name: 'My Own Shop', excluded: 'OWNER'),
        ],
        grantsJson: [],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.text('Rewards are paused at this store.'), findsOneWidget);
      expect(
        find.text('Rewards are not available for your account at this store.'),
        findsOneWidget,
      );
      // No draw is offered at a store that cannot give rewards.
      expect(find.byKey(const ValueKey('draw-card')), findsNothing);
    });

    testWidgets('the weekly draw shows status only, and no win unless told', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [storeJson()],
        grantsJson: [],
        drawsJson: {
          'biz1': drawJson(
            lastDraw: {
              'weekKey': '2026-W50',
              'status': 'DONE',
              'youWon': false,
              'winnersDrawn': 1,
              'namedWinners': ['ama'],
            },
          ),
        },
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.byKey(const ValueKey('draw-card')), findsOneWidget);
      expect(find.text('Your entries this week: 4'), findsOneWidget);
      expect(find.text('The last draw has been made.'), findsOneWidget);
      expect(find.text('Winners who chose to be named: ama'), findsOneWidget);
      expect(find.textContaining('You won'), findsNothing);
    });

    testWidgets('a win is shown only when the server says youWon', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [storeJson()],
        grantsJson: [],
        drawsJson: {
          'biz1': drawJson(
            myEntries: null,
            lastDraw: {
              'weekKey': '2026-W50',
              'status': 'DONE',
              'youWon': true,
              'winnersDrawn': 1,
              'namedWinners': <String>[],
            },
          ),
        },
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.textContaining('You won the last draw'), findsOneWidget);
      expect(find.text('Your entries this week: $kUnknown'), findsOneWidget);
    });

    testWidgets('a store with no draw shows no draw card', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [storeJson()],
        grantsJson: [],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.byKey(const ValueKey('draw-card')), findsNothing);
    });

    testWidgets('name-in-draws is off until the server says on, then saves', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [storeJson()],
        grantsJson: [],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.text('Name me in draws'), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('name-in-draw-toggle')));
      await t.tap(find.byKey(const ValueKey('name-in-draw-toggle')));
      await settle(t);
      expect(repo.setNameCalls, [true]);
      expect(repo.prefs.nameInDraw, isTrue);
    });

    testWidgets('empty list says so', (t) async {
      final tp = (await t.runAsync(theme))!;
      await t.pumpWidget(
        harness(tp, FakeRewardsRepository(storesJson: [], grantsJson: [])),
      );
      await settle(t);
      expect(find.text('No rewards yet'), findsOneWidget);
    });

    testWidgets('503 shows "not available yet" with no retry spinner', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesError: const RewardsNotAvailable(),
        grantsError: const RewardsNotAvailable(),
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.text('Rewards are not available yet'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      // The headline summary does not invent a number.
      expect(find.text('Vouchers ready: $kUnknown'), findsOneWidget);
    });

    testWidgets('offline offers a retry that reloads', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesError: const RewardsOffline(),
        grantsError: const RewardsOffline(),
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(find.text('You are offline'), findsOneWidget);
      repo.storesError = null;
      repo.storesJson = [storeJson()];
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(find.text('Kofi Kitchen'), findsOneWidget);
    });
  });

  group('vouchers tab', () {
    testWidgets('active, used and expired are sectioned', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [storeJson()],
        grantsJson: [
          voucherJson(id: 'g1'),
          voucherJson(id: 'g2', status: 'REDEEMED', title: 'Used one'),
          voucherJson(id: 'g3', status: 'EXPIRED', title: 'Old one'),
          voucherJson(id: 'g4', status: 'REVOKED', title: 'Pulled one'),
        ],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      await openVouchers(t);

      expect(find.text('ACTIVE'), findsNothing); // eyebrow is as written
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Used'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text('Show code'), findsOneWidget); // only the active one
      expect(find.text('Cancelled by the store'), findsOneWidget);
      expect(
        find.text('20% off your next order on GHS 50.00 or more'),
        findsWidgets,
      );
    });

    testWidgets('empty wallet says a voucher is a discount, not money', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      await t.pumpWidget(
        harness(tp, FakeRewardsRepository(storesJson: [], grantsJson: [])),
      );
      await settle(t);
      await openVouchers(t);
      expect(find.text('No vouchers yet'), findsOneWidget);
      expect(find.textContaining('a discount, not money'), findsOneWidget);
    });

    testWidgets('tapping Show code opens the server code, QR and expiry', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [],
        grantsJson: [voucherJson()],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      await openVouchers(t);
      await t.tap(find.text('Show code'));
      await settle(t);

      expect(repo.codeFor, ['g1']);
      expect(find.byKey(const ValueKey('voucher-qr')), findsOneWidget);
      expect(find.text('ABCD 2345'), findsOneWidget);
      expect(find.byKey(const ValueKey('voucher-code-expiry')), findsOneWidget);
      expect(find.byKey(const ValueKey('voucher-waiting')), findsOneWidget);
      // Nothing says it was used: the server has not said so.
      expect(find.text('Used'), findsNothing);
    });
  });

  group('redeem code screen', () {
    final voucher = Voucher.fromJson(voucherJson())!;

    testWidgets('a refused code shows the server words and no retry for a '
        'settled voucher', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        codeError: const RewardsRefused(
          'This voucher is expired.',
          code: 'VOUCHER_EXPIRED',
          statusCode: 409,
        ),
      );
      await t.pumpWidget(
        harness(tp, repo, home: VoucherCodeScreen(voucher: voucher)),
      );
      await settle(t);
      expect(find.text('This voucher is expired.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.byKey(const ValueKey('voucher-qr')), findsNothing);
    });

    testWidgets('offline offers to try again, and then shows the code', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(codeError: const RewardsOffline());
      await t.pumpWidget(
        harness(tp, repo, home: VoucherCodeScreen(voucher: voucher)),
      );
      await settle(t);
      expect(find.text('You are offline'), findsOneWidget);
      repo.codeError = null;
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(find.byKey(const ValueKey('voucher-qr')), findsOneWidget);
    });

    testWidgets('503 says codes are not available yet', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        codeError: const RewardsNotAvailable(),
      );
      await t.pumpWidget(
        harness(tp, repo, home: VoucherCodeScreen(voucher: voucher)),
      );
      await settle(t);
      expect(find.text('Codes are not available yet'), findsOneWidget);
    });

    testWidgets('a code that has run out offers a new one', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        codeResult: VoucherCode(
          grantId: 'g1',
          code: 'ZZZZ9999',
          codeExpiresAt: DateTime.now().subtract(const Duration(seconds: 5)),
        ),
      );
      await t.pumpWidget(
        harness(tp, repo, home: VoucherCodeScreen(voucher: voucher)),
      );
      await settle(t);
      expect(find.text('This code has run out'), findsOneWidget);
      expect(find.text('ZZZZ 9999'), findsNothing);
      expect(find.text('Get a new code'), findsOneWidget);
    });

    testWidgets('Used appears only after the server list says redeemed', (
      t,
    ) async {
      final tp = (await t.runAsync(theme))!;
      var now = DateTime(2026, 12, 15, 12);
      final repo = FakeRewardsRepository(
        grantsJson: [voucherJson()],
        codeResult: VoucherCode(
          grantId: 'g1',
          code: 'ABCD2345',
          codeExpiresAt: now.add(const Duration(minutes: 10)),
        ),
      );
      await t.pumpWidget(
        harness(
          tp,
          repo,
          home: VoucherCodeScreen(
            voucher: voucher,
            clock: () => now,
            pollEvery: const Duration(seconds: 2),
          ),
        ),
      );
      await settle(t);
      expect(find.byKey(const ValueKey('voucher-waiting')), findsOneWidget);

      // The till has not confirmed: a poll changes nothing on screen.
      now = now.add(const Duration(seconds: 3));
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(find.byKey(const ValueKey('voucher-waiting')), findsOneWidget);
      expect(find.text('Used'), findsNothing);

      // The server now says REDEEMED.
      repo.grantsJson = [voucherJson(status: 'REDEEMED')];
      now = now.add(const Duration(seconds: 3));
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      await t.pump();
      expect(find.text('Used'), findsOneWidget);
      expect(find.byKey(const ValueKey('voucher-qr')), findsNothing);
    });
  });

  group('ring, tiers and large text', () {
    for (final entry in {
      AzTierOverride.full: 'rewards-ring-animated',
      AzTierOverride.lite: 'rewards-ring-still',
      AzTierOverride.still: 'rewards-ring-still',
    }.entries) {
      testWidgets('the ring on ${entry.key.name}: ${entry.value}', (t) async {
        final tp = (await t.runAsync(theme))!;
        await t.pumpWidget(
          harness(
            tp,
            FakeRewardsRepository(storesJson: [storeJson()], grantsJson: []),
            tier: entry.key,
          ),
        );
        await settle(t);
        expect(find.byKey(ValueKey(entry.value)), findsOneWidget);
      });
    }

    testWidgets('reduced motion forces the still ring even on Full', (t) async {
      final tp = (await t.runAsync(theme))!;
      await t.pumpWidget(
        harness(
          tp,
          FakeRewardsRepository(storesJson: [storeJson()], grantsJson: []),
          tier: AzTierOverride.full,
          reduceMotion: true,
        ),
      );
      await settle(t);
      expect(find.byKey(const ValueKey('rewards-ring-still')), findsOneWidget);
      expect(find.byKey(const ValueKey('rewards-ring-animated')), findsNothing);
    });

    testWidgets('lays out at 2x text with no overflow', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [
          storeJson(rules: [orderRule(), spendRule(), streakRule()]),
        ],
        grantsJson: [
          voucherJson(),
          voucherJson(id: 'g2', status: 'EXPIRED'),
        ],
        drawsJson: {'biz1': drawJson()},
      );
      await t.pumpWidget(harness(tp, repo, textScale: 2));
      await settle(t);
      expect(t.takeException(), isNull);
      await openVouchers(t);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Show code'));
      await settle(t);
      expect(t.takeException(), isNull);
    });

    testWidgets('actions are at least 48dp tall', (t) async {
      final tp = (await t.runAsync(theme))!;
      final repo = FakeRewardsRepository(
        storesJson: [storeJson()],
        grantsJson: [voucherJson()],
      );
      await t.pumpWidget(harness(tp, repo));
      await settle(t);
      expect(t.getSize(find.text('Stores').first).height, greaterThan(0));
      final tab = find.ancestor(
        of: find.text('Vouchers'),
        matching: find.byType(InkWell),
      );
      expect(t.getSize(tab.first).height, greaterThanOrEqualTo(48));
      await openVouchers(t);
      final show = find.ancestor(
        of: find.text('Show code'),
        matching: find.byType(InkWell),
      );
      expect(t.getSize(show.first).height, greaterThanOrEqualTo(48));
    });
  });

  test('no screen file mentions USDC or a ranking', () {
    for (final f in Directory('lib/rewards').listSync().whereType<File>()) {
      final text = f.readAsStringSync().toLowerCase();
      expect(text.contains('usdc'), isFalse, reason: f.path);
      expect(text.contains('leaderboard'), isFalse, reason: f.path);
      expect(text.contains('rank #'), isFalse, reason: f.path);
    }
  });
}
