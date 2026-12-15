// Home in the launch edition (15 Dec 2026): a social-first Home with no
// wallet. The balance card, the Visa deck, the Save / Susu / Bills modules
// and anything locked or behind glass are not on it; the member's identity,
// the chats row, the five worlds and Recently viewed are.
//
// (The wallet-pinned Home tests run with the launch edition OFF, where the
// wallet still mounts exactly as before.)
import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/auth_provider.dart';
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
  List<InboxEntry> chats = const [],
  List<RecentView> views = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(_loadFonts);
  await tester.binding.setSurfaceSize(_surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      launchEditionServerProvider.overrideWith((ref) => true),
      authProvider.overrideWith((ref) => AuthProvider()),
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

class _FixedViews extends RecentViewsNotifier {
  _FixedViews(List<RecentView> v) {
    state = v;
  }
}

void main() {
  testWidgets('launch edition: no wallet, no lock, no glass on Home', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(HomeBalanceCard), findsNothing);
    expect(find.byType(WalletCardDeck), findsNothing);
    expect(find.byType(WalletModulesRow), findsNothing);
    expect(find.textContaining('Opening soon'), findsNothing);
    expect(find.text('Balance'), findsNothing);
    expect(find.text('Visa'), findsNothing);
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
