// =============================================================================
// SAVE, VAULTS, SUSU AND BILLS IN THE TWO TONES — phone-size screenshots.
//
// Not a golden comparison: these render the real screens in AzTwoToneFrame
// with realistic member data, at 360x640 and 390x844, light and dark, money
// locked and unlocked, so a pull request can show what they look like. They
// only run when AZ_CAPTURE is set:
//
//   AZ_CAPTURE=1 flutter test test/captures/money_frames_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/money_frames/.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/vault_provider.dart';
import 'package:azaman/screens/bills/bills_home_screen.dart';
import 'package:azaman/screens/savings_screen.dart';
import 'package:azaman/screens/susu/susu_hub_screen.dart';
import 'package:azaman/screens/vault/vault_list_screen.dart';
import 'package:azaman/services/bills/bills_gateway.dart';

import '../goldens/golden_harness.dart';
import '../support/money_access_test_support.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

// ── Fixtures, in the shapes the server sends ─────────────────────────────

class _Savings extends SavingsOverviewNotifier {
  @override
  Future<SavingsOverview> build() async {
    final soon = DateTime.now().add(const Duration(days: 3, hours: 2));
    final later = DateTime.now().add(const Duration(days: 9, hours: 2));
    return SavingsOverview({
      'totalSavedGhs': 4860.5,
      'activeGoalCount': 2,
      'upcomingDues': [
        {
          'goalId': 'g1',
          'name': 'Rent',
          'dueDate': soon.toIso8601String(),
          'amount': 150,
        },
      ],
      'goals': [
        {
          'id': 'g1',
          'name': 'Rent',
          'status': 'ACTIVE',
          'currentAmountGhs': 1530,
          'targetAmountGhs': 3000,
          'nextDueDate': soon.toIso8601String(),
          'isLocked': true,
        },
        {
          'id': 'g2',
          'name': 'New phone',
          'status': 'ACTIVE',
          'currentAmountGhs': 2830.5,
          'targetAmountGhs': 3200,
          'nextDueDate': later.toIso8601String(),
          'isLocked': false,
        },
        {
          'id': 'g3',
          'name': 'School fees',
          'status': 'PAUSED',
          'currentAmountGhs': 500,
          'targetAmountGhs': 4000,
          'isLocked': true,
        },
      ],
    });
  }
}

class _Vaults extends VaultsNotifier {
  @override
  Future<List<Vault>> build() async => [
    Vault.fromJson({
      'id': 'v1',
      'name': 'December travel',
      'targetAmountUsdc': 400,
      'currentAmountUsdc': 260,
      'status': 'ACTIVE',
      'startDate': '2026-09-01T00:00:00Z',
      'maturityDate': '2027-03-01T00:00:00Z',
      'isLocked': true,
      'earlyBreakPenaltyPct': 2,
      'streakCount': 6,
      'longestStreak': 6,
      'missedCount': 0,
      'consistencyScore': 0.92,
      'totalAzmEarned': 41,
    }),
    Vault.fromJson({
      'id': 'v2',
      'name': 'Emergency fund',
      'targetAmountUsdc': 1000,
      'currentAmountUsdc': 1000,
      'status': 'COMPLETED',
      'startDate': '2026-01-10T00:00:00Z',
      'maturityDate': '2026-11-10T00:00:00Z',
      'isLocked': true,
      'earlyBreakPenaltyPct': 2,
      'streakCount': 0,
      'longestStreak': 14,
      'missedCount': 1,
      'consistencyScore': 0.8,
      'totalAzmEarned': 120,
    }),
  ];
}

class _Susus extends SusuListNotifier {
  @override
  Future<List<SusuSummary>> build() async {
    final soon = DateTime.now().add(const Duration(days: 2, hours: 3));
    final week = DateTime.now().add(const Duration(days: 6, hours: 3));
    Map<String, dynamic> row({
      required String id,
      required String name,
      required String status,
      required num contribution,
      required String frequency,
      required int total,
      int? slot,
      Map<String, dynamic>? cycle,
    }) => {
      'id': id,
      'status': status,
      'contributionUsdc': contribution,
      'frequency': frequency,
      'totalCycles': total,
      'members': [
        {'id': 'm-$id', 'status': 'ACTIVE', 'cycleSlot': slot},
      ],
      'cycles': [?cycle],
      'groupChat': {'id': 'gc-$id', 'name': name},
    };
    return [
      for (final j in [
        row(
          id: 's1',
          name: 'Market Mamas',
          status: 'ACTIVE',
          contribution: 25,
          frequency: 'WEEKLY',
          total: 8,
          slot: 5,
          cycle: {
            'id': 'c1',
            'cycleNumber': 4,
            'collectionDate': soon.toIso8601String(),
            'payoutUserId': 12,
            'payoutAmount': 200,
          },
        ),
        row(
          id: 's2',
          name: 'Trotro crew',
          status: 'ACTIVE',
          contribution: 10,
          frequency: 'DAILY',
          total: 12,
          slot: 2,
          cycle: {
            'id': 'c2',
            'cycleNumber': 9,
            'collectionDate': week.toIso8601String(),
            'payoutUserId': 31,
          },
        ),
        row(
          id: 's3',
          name: 'Office circle',
          status: 'CONFIGURING',
          contribution: 50,
          frequency: 'MONTHLY',
          total: 6,
        ),
        row(
          id: 's4',
          name: 'Church harvest',
          status: 'COMPLETED',
          contribution: 20,
          frequency: 'WEEKLY',
          total: 10,
          slot: 7,
        ),
      ])
        SusuSummary.fromJson(j),
    ];
  }

  @override
  Future<void> refresh() async {}
}

class _Bills extends UnavailableBillsGateway {
  _Bills({required this.live});

  final bool live;

  @override
  Future<BillsAvailability> availability() async => live
      ? const BillsAvailability(
          isAvailable: true,
          categories: [
            BillsCategory(
              id: 'ELECTRICITY',
              label: 'Electricity',
              billerCount: 2,
            ),
            BillsCategory(id: 'WATER', label: 'Water', billerCount: 1),
            BillsCategory(id: 'TV', label: 'Television'),
            BillsCategory(id: 'INTERNET', label: 'Internet'),
          ],
        )
      : BillsAvailability.unavailable;

  @override
  Future<BillsHubSnapshot> hub() async => const BillsHubSnapshot(
    savedAccounts: [
      SavedBillAccount(
        id: 'a1',
        billerId: 'POWER:PREPAID',
        billerName: 'Prepaid power',
        categoryId: 'ELECTRICITY',
        identifierMasked: '•••• 5678',
        alias: 'My Apartment',
        verificationStatus: 'UNVERIFIED',
        isPrimary: true,
        reminderDayOfMonth: 25,
      ),
      SavedBillAccount(
        id: 'a2',
        billerId: 'WATER:POSTPAID',
        billerName: 'Water service',
        categoryId: 'WATER',
        identifierMasked: '•••• 0142',
        verificationStatus: 'UNVERIFIED',
      ),
    ],
  );
}

// ── Capture ──────────────────────────────────────────────────────────────

Future<void> _fonts() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
}

Future<void> _shot(
  WidgetTester tester, {
  required String screen,
  required Size size,
  required bool dark,
  required bool unlocked,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );

  final Widget body = switch (screen) {
    'save' => const SavingsScreen(),
    'vaults' => const VaultListScreen(),
    'susu' => const SusuHubScreen(),
    _ => const BillsHomeScreen(),
  };

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        savingsOverviewProvider.overrideWith(_Savings.new),
        vaultsProvider.overrideWith(_Vaults.new),
        susuListProvider.overrideWith(_Susus.new),
        billsGatewayProvider.overrideWithValue(
          _Bills(live: screen != 'bills_unavailable'),
        ),
        if (unlocked) unlockedMoneyAccess(),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              padding: const EdgeInsets.only(top: 24),
              disableAnimations: true,
            ),
            child: body,
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  final name =
      '${screen}_${size.width.toInt()}x${size.height.toInt()}_'
      '${dark ? 'dark' : 'light'}_${unlocked ? 'unlocked' : 'locked'}';
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile('../../docs/screenshots/money_frames/$name.png'),
  );
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 11));
}

void main() {
  for (final screen in [
    'save',
    'vaults',
    'susu',
    'bills',
    'bills_unavailable',
  ]) {
    for (final size in const [Size(360, 640), Size(390, 844)]) {
      for (final dark in [false, true]) {
        for (final unlocked in [true, false]) {
          // The unavailable Bills page holds nothing private: one lock state.
          if (screen == 'bills_unavailable' && !unlocked) continue;
          testWidgets(
            'Money frames, $screen ${size.width.toInt()}x'
            '${size.height.toInt()} ${dark ? 'dark' : 'light'} '
            '${unlocked ? 'unlocked' : 'locked'}',
            (tester) => _shot(
              tester,
              screen: screen,
              size: size,
              dark: dark,
              unlocked: unlocked,
            ),
            skip: !_capture,
          );
        }
      }
    }
  }
}
