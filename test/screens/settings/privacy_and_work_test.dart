// Privacy: the switch moves when the server has answered, never before.
// Work: one tap away, and only for people who have some.

import 'dart:async';
import 'package:azaman/services/api_client.dart';
import 'package:http/http.dart' as http;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/marketplace/browse/store_interests.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/screens/settings/privacy_screen.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/work_card.dart';
import 'package:azaman/screens/settings_screen.dart' show SettingsScreen;
import 'package:azaman/widgets/az_toggle.dart';

class _RankingApi extends ApiClient {
  final calls = <Map<String, dynamic>>[];
  final answer = Completer<http.Response>();

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    expect(endpoint, '/recommendation-feedback/reset');
    expect(requireAuth, isTrue);
    calls.add(body);
    return answer.future;
  }
}

class _Card implements AzamanIdRepository {
  _Card(this.found, {this.loads = true});
  bool found;
  bool loads;
  Completer<bool>? pending;
  final asked = <bool>[];

  @override
  Future<AzamanIdData> load() async {
    if (!loads) throw const AzamanIdLoadError();
    return AzamanIdData(username: 'kofi', discoverable: found);
  }

  @override
  Future<bool> setDiscoverable(bool enabled) {
    asked.add(enabled);
    return (pending = Completer<bool>()).future;
  }

  @override
  Future<AzamanIdScanned> lookup(String number) => throw UnimplementedError();
}

class _Safety implements SafetyService {
  _Safety(this.answer);
  final Future<List<BlockedPerson>> Function() answer;

  @override
  Future<List<BlockedPerson>> blocks() => answer();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  List<Override> overrides = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => Stream.value(null)),
        ...overrides,
      ],
      child: MaterialApp(home: home),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  bool toggled(WidgetTester tester) =>
      tester.widget<AzToggle>(find.byType(AzToggle)).value;

  for (final valid in [true, false]) {
    testWidgets(
      'ranking reset waits for scoped confirmation and a valid count ($valid)',
      (tester) async {
        final api = _RankingApi();
        await _pump(
          tester,
          const PrivacyScreen(),
          overrides: [
            storeInterestAccountProvider.overrideWithValue('42'),
            apiClientProvider.overrideWithValue(api),
            azamanIdRepositoryProvider.overrideWithValue(_Card(true)),
            safetyServiceProvider.overrideWithValue(_Safety(() async => [])),
          ],
        );
        await tester.pump();
        final row = find.byKey(const Key('reset-ranking'));
        await tester.ensureVisible(row);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(api.calls, isEmpty);
        await tester.tap(find.byKey(const Key('reset-ranking-confirm')));
        await tester.pumpAndSettle();
        expect(api.calls, [
          {'expectedMember': '42'},
        ]);
        expect(find.textContaining('Choices reset.'), findsNothing);
        api.answer.complete(
          http.Response(
            valid
                ? '{"success":true,"state":"NONE","removed":2}'
                : '{"success":true,"state":"NONE","removed":-1}',
            200,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            valid ? 'Choices reset.' : 'Could not confirm the reset.',
          ),
          findsOneWidget,
        );
        expect(api.calls, hasLength(1));
      },
    );
  }

  testWidgets(
    'Marketplace interests are optional and can be cleared independently',
    (tester) async {
      final card = _Card(true);
      await _pump(
        tester,
        const PrivacyScreen(),
        overrides: [
          storeInterestAccountProvider.overrideWithValue('42'),
          azamanIdRepositoryProvider.overrideWithValue(card),
          safetyServiceProvider.overrideWithValue(_Safety(() async => [])),
        ],
      );
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PrivacyScreen)),
        listen: false,
      );
      final toggle = find.descendant(
        of: find.byKey(const ValueKey('store-suggestions')),
        matching: find.byType(AzToggle),
      );
      expect(tester.widget<AzToggle>(toggle).value, isFalse);
      await tester.ensureVisible(find.text('Personalised suggestions'));
      await tester.tap(find.text('Personalised suggestions'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<AzToggle>(toggle).value, isTrue);
      await container
          .read(storeInterestsProvider.notifier)
          .visit(
            BusinessProfile.fromJson({
              'user': <String, dynamic>{'id': 9},
              'id': '1',
              'bizId': 'BIZ-1',
              'businessName': 'Bakery',
              'category': 'FOOD_BEVERAGE',
              'subcategory': 'BAKERY',
              'isVerified': true,
            }),
          );
      await tester.pump();
      final clear = find.text('Clear interests');
      await tester.ensureVisible(clear);
      await tester.tap(clear);
      await tester.pump();
      await tester.pump();
      expect(clear, findsNothing);
      expect(tester.widget<AzToggle>(toggle).value, isTrue);
      await tester.ensureVisible(find.text('Personalised suggestions'));
      await tester.tap(find.text('Personalised suggestions'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<AzToggle>(toggle).value, isFalse);
      expect(card.asked, isEmpty);
    },
  );

  testWidgets('the switch waits for the answer and shows what it was', (
    tester,
  ) async {
    final card = _Card(false);
    await _pump(
      tester,
      const PrivacyScreen(),
      overrides: [
        azamanIdRepositoryProvider.overrideWithValue(card),
        safetyServiceProvider.overrideWithValue(_Safety(() async => [])),
      ],
    );
    expect(toggled(tester), isFalse);

    await tester.tap(find.byType(AzToggle), warnIfMissed: false);
    await tester.pump();
    expect(card.asked, [true]);
    expect(find.text('Saving…'), findsOneWidget);
    expect(toggled(tester), isFalse, reason: 'not confirmed yet');

    // A second tap while saving asks nothing.
    await tester.tap(find.byType(AzToggle), warnIfMissed: false);
    await tester.pump();
    expect(card.asked, [true]);

    card.pending!.complete(true);
    await tester.pump();
    expect(toggled(tester), isTrue);
    expect(find.text('Saving…'), findsNothing);
  });

  testWidgets('a failed save keeps the old choice, says so, and retries', (
    tester,
  ) async {
    final card = _Card(true);
    await _pump(
      tester,
      const PrivacyScreen(),
      overrides: [
        azamanIdRepositoryProvider.overrideWithValue(card),
        safetyServiceProvider.overrideWithValue(_Safety(() async => [])),
      ],
    );
    await tester.tap(find.byType(AzToggle), warnIfMissed: false);
    await tester.pump();
    card.pending!.completeError(const AzamanIdLoadError());
    await tester.pump();
    expect(toggled(tester), isTrue);
    expect(find.text('Not saved. It is still on.'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(card.asked, [false, false]);
    card.pending!.complete(false);
    await tester.pump();
    expect(toggled(tester), isFalse);
    expect(find.textContaining('Not saved'), findsNothing);
  });

  testWidgets('what could not be read is never shown as off or as none', (
    tester,
  ) async {
    await _pump(
      tester,
      const PrivacyScreen(),
      overrides: [
        azamanIdRepositoryProvider.overrideWithValue(
          _Card(false, loads: false),
        ),
        safetyServiceProvider.overrideWithValue(
          _Safety(() async => throw const SafetyException('No connection.')),
        ),
      ],
    );
    expect(find.byType(AzToggle), findsNothing);
    expect(find.text('We could not load this'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('nearby shops appear only when they can be offered', (
    tester,
  ) async {
    for (final offered in [false, true]) {
      await _pump(
        tester,
        const PrivacyScreen(),
        overrides: [
          azamanIdRepositoryProvider.overrideWithValue(_Card(false)),
          safetyServiceProvider.overrideWithValue(_Safety(() async => [])),
          nearbyShopsOfferedProvider.overrideWithValue(offered),
        ],
      );
      expect(
        find.text('Find shops around me'),
        offered ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('no work: no card, no empty heading, no search result', (
    tester,
  ) async {
    await _pump(
      tester,
      const SettingsScreen(),
      overrides: [workEntriesProvider.overrideWithValue(const [])],
    );
    expect(find.byKey(const ValueKey('settings-work-card')), findsNothing);
    // Not known yet, so opening one is not offered either.
    expect(find.byKey(const ValueKey('settings-open-business')), findsNothing);
  });

  testWidgets('no business: a way to open one, at any text size', (
    tester,
  ) async {
    for (final places in [
      const <WorkEntry>[],
      const [WorkEntry(name: 'Adom Kitchen', owner: false, workplaceId: 'a')],
    ]) {
      await _pump(
        tester,
        const SettingsScreen(),
        overrides: [
          workEntriesProvider.overrideWithValue(places),
          mayOpenBusinessProvider.overrideWithValue(true),
        ],
      );
      expect(find.text('Sell on Azaman'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Open a business on Azaman'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('one place: its name and one button', (tester) async {
    await _pump(
      tester,
      const SettingsScreen(),
      overrides: [
        workEntriesProvider.overrideWithValue(const [
          WorkEntry(name: 'Adom Kitchen', owner: false, workplaceId: 'a'),
        ]),
      ],
    );
    expect(find.text('Adom Kitchen'), findsOneWidget);
    expect(find.text('Your work'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('several places: Open asks which one', (tester) async {
    await _pump(
      tester,
      const SettingsScreen(),
      overrides: [
        workEntriesProvider.overrideWithValue(const [
          WorkEntry(name: 'Adom Kitchen', owner: true),
          WorkEntry(name: 'Osu Hotel', owner: false, workplaceId: 'b'),
        ]),
      ],
    );
    expect(find.text('Your business, and 1 more place'), findsOneWidget);
    expect(find.text('Osu Hotel'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-work-open')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Osu Hotel'), findsOneWidget);
    expect(find.text('You work here'), findsOneWidget);
  });
}
