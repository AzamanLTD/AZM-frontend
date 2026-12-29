import 'dart:convert';

import 'package:azaman/marketplace/browse/store_interests.dart';
import 'package:azaman/models/business_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

BusinessProfile store(
  String id, {
  String group = 'RETAIL_FASHION',
  String category = 'RETAIL',
  int owner = 7,
  bool suspended = false,
  bool verified = true,
  bool test = false,
  String? code,
}) => BusinessProfile.fromJson({
  'id': id,
  'bizId': code ?? 'BIZ-$id',
  'businessName': 'Shop $id',
  'category': category,
  'subcategory': group,
  'user': <String, dynamic>{'id': owner},
  'isVerified': verified,
  'isSuspended': suspended,
  'isTesting': test,
});

Future<ProviderContainer> session(String? id) async {
  final container = ProviderContainer(
    overrides: [storeInterestAccountProvider.overrideWithValue(id)],
  );
  addTearDown(container.dispose);
  await container.read(storeInterestsProvider.notifier).settled;
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'category counts expire together without extending the window on each visit',
    () async {
      var now = DateTime.utc(2026, 12, 1);
      StoreInterestController spawn() {
        final c = StoreInterestController('42', clock: () => now);
        addTearDown(c.dispose);
        return c;
      }

      final original = spawn();
      await original.setEnabled(true);
      await original.visit(store('coat'));
      now = now.add(const Duration(days: 29));
      await original.visit(store('shirt'));
      expect(original.state.counts, {'RETAIL_FASHION': 2});
      now = now.add(const Duration(days: 1));
      final reopened = spawn();
      await reopened.settled;
      expect(reopened.state.enabled, isTrue);
      expect(reopened.state.counts, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(prefs.getKeys().single),
        isNot(contains('RETAIL_FASHION')),
      );
      await reopened.visit(store('phone', group: 'RETAIL_PHONES'));
      now = now.add(const Duration(days: 31));
      await reopened.visit(store('shirt'));
      expect(reopened.state.counts, {'RETAIL_FASHION': 1});
    },
  );

  test('no account or consent means no stored categories', () async {
    final prefs = await SharedPreferences.getInstance();
    final guest = await session(null);
    await guest.read(storeInterestsProvider.notifier).setEnabled(true);
    final member = await session('42');
    await member.read(storeInterestsProvider.notifier).visit(store('one'));
    expect(member.read(storeInterestsProvider).enabled, isFalse);
    expect(prefs.getKeys(), isEmpty);
  });

  test(
    'fixed categories survive reload for one account without storing a store or a search',
    () async {
      final first = await session('42');
      final control = first.read(storeInterestsProvider.notifier);
      await control.setEnabled(true);
      for (var i = 0; i < 12; i++) {
        await control.visit(store('sensitive'));
      }
      await control.visit(store('fake', group: 'sensitive'));
      await control.visit(store('internal', test: true));
      await control.visit(store('paused', suspended: true));
      await control.visit(store('owner', owner: 42));
      await control.visit(store('unknown', verified: false));
      await control.visit(
        store('coffee', category: 'FOOD_BEVERAGE', group: 'CAFE_COFFEE'),
      );
      final prefs = await SharedPreferences.getInstance();
      final key = prefs.getKeys().single;
      expect(
        prefs.getString(key),
        jsonEncode({
          'enabled': true,
          'counts': {'RETAIL_FASHION': 8, 'CAFE_COFFEE': 1},
          'resetDay':
              (DateTime.now().millisecondsSinceEpoch ~/
                  Duration.millisecondsPerDay) +
              30,
        }),
      );
      final next = await session('43');
      expect(next.read(storeInterestsProvider).enabled, isFalse);
      final original = await session('42');
      expect(original.read(storeInterestsProvider).counts, {
        'RETAIL_FASHION': 8,
        'CAFE_COFFEE': 1,
      });
    },
  );

  test(
    'clear and disable win over queued writes and only affect this account',
    () async {
      final first = await session('42');
      final next = await session('43');
      final control = first.read(storeInterestsProvider.notifier);
      final other = next.read(storeInterestsProvider.notifier);
      await control.setEnabled(true);
      await other.setEnabled(true);
      await other.visit(store('remain'));
      await Future.wait([control.visit(store('A')), control.clear()]);
      expect(first.read(storeInterestsProvider).enabled, isTrue);
      expect(first.read(storeInterestsProvider).counts, isEmpty);
      await Future.wait([
        control.visit(store('B')),
        control.setEnabled(false),
        control.visit(store('C')),
      ]);
      await control.clear();
      expect(first.read(storeInterestsProvider).enabled, isFalse);
      expect((await SharedPreferences.getInstance()).getKeys(), hasLength(1));
      final restored = await session('43');
      expect(restored.read(storeInterestsProvider).counts, {
        'RETAIL_FASHION': 1,
      });
    },
  );

  test(
    'only verified alternative shops can rank, with stable ties and three slots',
    () {
      const interests = StoreInterests(
        enabled: true,
        counts: {'RETAIL_PHONES': 4},
      );
      final current = store('one');
      final results = interests.suggestions(
        current,
        [
          current,
          store('same', code: 'BIZ-one'),
          store('own', owner: 42),
          store('blocked', owner: 99),
          store('fake', test: true),
          store('paused', suspended: true),
          store('unverified', verified: false),
          store('no-owner', owner: 0),
          store('eat', category: 'FOOD_BEVERAGE', group: 'CAFE_COFFEE'),
          store('two'),
          store('two'),
          store('three'),
          store('four'),
          store('five', group: 'RETAIL_PHONES'),
        ],
        '42',
        {99: true},
      );
      expect(results.map((s) => s.id), ['five', 'two', 'three']);
      expect(
        const StoreInterests().suggestions(current, results, '42', {}),
        isEmpty,
      );
      expect(interests.suggestions(current, results, '42', {7: true}), isEmpty);
    },
  );
}
