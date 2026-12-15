// The loyalty cards screen: real stamp counts (never a leaked placeholder),
// a dash for unknown values, the two tones, and honest loading, empty and
// failed states.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/loyalty_cards_screen.dart';

class _Fixed extends LoyaltyCardsNotifier {
  _Fixed(this._cards, {this.fail = false});
  final List<Map<String, dynamic>> _cards;
  final bool fail;
  int loads = 0;

  @override
  Future<void> load() async {
    loads++;
    state = fail
        ? AsyncValue.error(Exception('x'), StackTrace.empty)
        : AsyncValue.data(_cards);
  }
}

Map<String, dynamic> _card(
  String type, {
  int? stamps,
  num? points,
  String biz = 'Mama Esi Kitchen',
}) => {
  'id': 'c1',
  if (stamps != null) 'stampsCollected': stamps,
  if (points != null) 'pointsBalance': points,
  'loyaltyProgram': {
    'id': 'p1',
    'type': type,
    'name': 'Club',
    'stampsRequired': 10,
    'rewardDescription': 'Free jollof',
    'businessProfile': {'businessName': biz},
  },
};

Future<_Fixed> _open(
  WidgetTester tester,
  List<Map<String, dynamic>> cards, {
  bool fail = false,
  bool reduceMotion = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final notifier = _Fixed(cards, fail: fail);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [loyaltyCardsProvider.overrideWith((ref) => notifier..load())],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: const LoyaltyCardsScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  return notifier;
}

void main() {
  testWidgets('a stamp card prints its real count, not a placeholder', (
    tester,
  ) async {
    await _open(tester, [_card('STAMP', stamps: 7)]);
    expect(find.text('7 / 10 stamps'), findsOneWidget);
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.byKey(const ValueKey('two_tone_upper')), findsOneWidget);
    expect(find.text('1 card'), findsOneWidget);
  });

  testWidgets('an unknown stamp count is a dash, never 0', (tester) async {
    await _open(tester, [_card('STAMP')]);
    expect(find.text('— / 10 stamps'), findsOneWidget);
    expect(find.text('0 / 10 stamps'), findsNothing);
  });

  testWidgets('an unknown points balance is a dash, never 0', (tester) async {
    await _open(tester, [_card('POINTS')]);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('a full card offers the redeem button', (tester) async {
    await _open(tester, [_card('STAMP', stamps: 10)]);
    expect(find.text('Redeem Reward'), findsOneWidget);
  });

  testWidgets('an empty list says so, and the count reads 0 cards', (
    tester,
  ) async {
    await _open(tester, const []);
    expect(find.byKey(const ValueKey('loyalty-empty')), findsOneWidget);
    expect(find.text('0 cards'), findsOneWidget);
  });

  testWidgets('a failed load shows a retry and the count stays unknown', (
    tester,
  ) async {
    final n = await _open(tester, const [], fail: true);
    expect(find.byKey(const ValueKey('loyalty-load-failed')), findsOneWidget);
    expect(find.text('Your cards: —'), findsOneWidget);
    final before = n.loads;
    await tester.tap(find.byKey(const ValueKey('loyalty-retry')));
    await tester.pump();
    expect(n.loads, before + 1);
  });

  testWidgets('cards are plain under reduced motion', (tester) async {
    await _open(tester, [_card('STAMP', stamps: 3)], reduceMotion: true);
    expect(find.text('3 / 10 stamps'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a business with no name still gets an initial', (tester) async {
    await _open(tester, [_card('STAMP', stamps: 1, biz: '')]);
    expect(find.text('?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
