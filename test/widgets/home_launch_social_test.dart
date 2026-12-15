// Home, both editions (15 Dec 2026): identity, greeting, the card hero with
// its four verbs, the Now deck, chats, the five worlds and Recently viewed.
// The pouch, the Visa deck, the Save / Susu / Bills modules and anything
// frosted or locked are not on it.
import '../support/money_access_test_support.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/home_summary_provider.dart';
import 'package:azaman/providers/marketplace_relevance_provider.dart';
import 'package:azaman/providers/marketplace_resume_provider.dart';
import 'package:azaman/services/home_summary_service.dart';
import 'package:azaman/providers/currency_provider.dart' show oracleRateProvider;
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/recent_views_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/widgets/home/home_balance_card.dart';
import 'package:azaman/widgets/home/home_chat_bubbles.dart';
import 'package:azaman/widgets/home/home_greeting.dart';
import 'package:azaman/widgets/home/wallet_card_deck.dart';
import 'package:azaman/widgets/home/wallet_modules.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _surface = Size(400, 900);
bool _fonts = false;

Future<void> _loadFonts() async {
  if (_fonts) return;
  final bytes = await File('assets/fonts/Inter-Variable.ttf').readAsBytes();
  final loader = FontLoader('Inter')
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
  _fonts = true;
}

Future<void> _pump(
  WidgetTester tester, {
  bool launch = true,
  List<InboxEntry> chats = const [],
  List<RecentView> views = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(_loadFonts);
  await tester.binding.setSurfaceSize(_surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      launchEditionServerProvider.overrideWith((ref) => launch),
      authProvider.overrideWith((ref) => AuthProvider()),
      unlockedMoneyAccess(),
      transactionHistoryProvider.overrideWith((ref) => _NoopHistoryNotifier()),
      balanceDataProvider.overrideWith(
        (ref) => const BalanceData(availableBalance: 100),
      ),
      oracleRateProvider.overrideWith((ref) => 1.0),
      homeSummaryProvider.overrideWith(
        (ref) => _NoopHomeSummaryNotifier(ref, HomeSummaryService()),
      ),
      marketplaceResumeProvider.overrideWithValue(null),
      marketplaceRelevanceProvider.overrideWithValue(null),
      unreadCountProvider.overrideWith((ref) => 0),
      homeChatEntriesProvider.overrideWith((ref) => chats),
      recentViewsProvider.overrideWith((ref) => _FixedViews(views)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: MediaQuery(
          data: const MediaQueryData(size: _surface, disableAnimations: true),
          child: const Scaffold(body: AzamanHomePage()),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

/// Takes the page down and lets the card's and the entrance's timers finish.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 10));
}

class _FixedViews extends RecentViewsNotifier {
  _FixedViews(List<RecentView> v) {
    state = v;
  }
}

void main() {
  testWidgets('Home has the card hero and four verbs, and no pouch, Visa '
      'deck, Save/Susu/Bills buttons or lock', (tester) async {
    for (final edition in [true, false]) {
      await _pump(tester, launch: edition);
      // The redesigned hero: the card, then Send, Request, Add and Scan.
      expect(find.byType(HomeBalanceCard), findsOneWidget);
      for (final v in ['send', 'request', 'add', 'scan']) {
        expect(find.byKey(ValueKey('home-verb-$v')), findsOneWidget);
      }
      // Gone from Home in both editions.
      expect(find.byType(WalletCardDeck), findsNothing);
      expect(find.byType(WalletModulesRow), findsNothing);
      expect(find.text('Visa'), findsNothing);
      expect(find.textContaining('Opening soon'), findsNothing);
      await _settle(tester);
    }
  });

  testWidgets('identity: name and Azaman ID, an unknown ID shows a dash', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('home-profile-avatar')), findsOneWidget);
    final id = tester.widget<Text>(
      find.byKey(const ValueKey('home-azaman-id')),
    );
    expect(id.data, '—');
  });

  testWidgets('the five worlds are entrances on Home', (tester) async {
    await _pump(tester);
    for (final w in ['eat', 'shop', 'stay', 'ride', 'fuel']) {
      expect(find.byKey(ValueKey('home-vertical-$w')), findsOneWidget);
    }
  });

  testWidgets('chats: an empty inbox says so, never a made-up chat', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('home-chats-empty')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-chat-unread')), findsNothing);
  });

  testWidgets('chats: real entries show with their unread count', (
    tester,
  ) async {
    await _pump(
      tester,
      chats: const [
        InboxEntry(
          kind: InboxKind.friend,
          id: 'f1',
          title: 'Ama',
          unread: 3,
          friendId: 7,
        ),
        InboxEntry(kind: InboxKind.group, id: 'g1', title: 'Friday Squad'),
      ],
    );
    expect(find.byKey(const ValueKey('home-chat-friend-f1')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-chat-group-g1')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('3 messages are waiting'), findsOneWidget);
  });

  testWidgets('recently viewed: empty is honest; filled shows the place', (
    tester,
  ) async {
    await _pump(tester);
    expect(
      find.byKey(const ValueKey('home-recent-views-empty')),
      findsOneWidget,
    );
    await _settle(tester);
    await _pump(
      tester,
      views: [
        RecentView(
          bizId: 'BIZ-1',
          name: 'Chef Abby',
          category: 'FOOD_BEVERAGE',
          viewedAt: DateTime(2026, 12, 15),
        ),
      ],
    );
    expect(find.byKey(const ValueKey('home-view-BIZ-1')), findsOneWidget);
    expect(find.text('Chef Abby'), findsOneWidget);
    expect(find.text('Eat'), findsWidgets);
    await _settle(tester);
  });

  test('greeting copy: unknown is never "0 waiting"', () {
    expect(homeHeadline(null), 'Where to today?');
    expect(homeHeadline(0), 'Where to today?');
    expect(homeHeadline(1), '1 message is waiting');
    expect(homeHeadline(5), '5 messages are waiting');
    expect(homePartOfDay(DateTime(2026, 12, 15, 8)), 'Good morning');
    expect(homePartOfDay(DateTime(2026, 12, 15, 13)), 'Good afternoon');
    expect(homePartOfDay(DateTime(2026, 12, 15, 20)), 'Good evening');
    expect(homeFirstName('  Kofi Mensah '), 'Kofi');
    expect(homeFirstName(''), isNull);
  });

  group('recent views store', () {
    test('newest first, one per place, capped, survives a reload', () async {
      SharedPreferences.setMockInitialValues({});
      final n = RecentViewsNotifier();
      await Future<void>.delayed(Duration.zero);
      for (var i = 0; i < kRecentViewsCap + 3; i++) {
        await n.record(bizId: 'B$i', name: 'Place $i', category: 'RETAIL');
      }
      await n.record(bizId: 'B5', name: 'Place 5', category: 'RETAIL');
      expect(n.state.length, kRecentViewsCap);
      expect(n.state.first.bizId, 'B5');
      expect(n.state.where((v) => v.bizId == 'B5').length, 1);
      final again = RecentViewsNotifier();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(again.state.first.bizId, 'B5');
      await again.clear();
      expect(again.state, isEmpty);
    });

    test('an entry without a name or id is ignored', () async {
      SharedPreferences.setMockInitialValues({});
      final n = RecentViewsNotifier();
      await n.record(bizId: '', name: 'x', category: 'RETAIL');
      await n.record(bizId: 'B1', name: '  ', category: 'RETAIL');
      expect(n.state, isEmpty);
    });
  });
}

class _NoopHistoryNotifier extends TransactionHistoryNotifier {
  @override
  Future<void> loadMore() async {}
}

class _NoopHomeSummaryNotifier extends HomeSummaryNotifier {
  _NoopHomeSummaryNotifier(super.ref, super.service);
}
