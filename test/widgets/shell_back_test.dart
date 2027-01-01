// Android Back in the shell: it closes what is open, then returns to the first
// tab, and only from the first tab leaves the app.

import 'dart:io';
import 'package:azaman/models/user_model.dart';
import 'dart:typed_data' show ByteData, Uint8List;

import 'package:flutter/material.dart';
import 'package:azaman/widgets/settings/az_reveal_drawer.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/main.dart' show MainWrapper;
import 'package:azaman/providers/auth_provider.dart' as auth_pkg;
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/widgets/home/plus_action_launcher.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

import '../support/money_access_test_support.dart';

bool _fontsLoaded = false;

Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  final bytes = await File('assets/fonts/Inter-Variable.ttf').readAsBytes();
  final loader = FontLoader('Inter')
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
  _fontsLoaded = true;
}

class _InertSearchNotifier extends BusinessSearchNotifier {
  _InertSearchNotifier() : super(BusinessService());

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

class _Session extends auth_pkg.AuthProvider {
  String id = 'first';
  @override
  bool get isAuthenticated => true;
  @override
  User get user => User(
    id: id,
    username: 'reader',
    email: 'reader@example.com',
    token: 'test',
    role: 'USER',
  );
  @override
  Future<void> fetchUserDetails() async {}
}

Future<void> _pumpShell(
  WidgetTester tester, {
  bool reduceMotion = false,
  _Session? session,
}) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
  });
  await tester.runAsync(_loadFonts);
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final container = ProviderContainer(
    overrides: [
      auth_pkg.authProvider.overrideWith(
        (ref) => session ?? auth_pkg.AuthProvider(),
      ),
      unlockedMoneyAccess(),
      unreadCountProvider.overrideWith((ref) => 0),
      balanceDataProvider.overrideWith(
        (ref) => const BalanceData(availableBalance: 100),
      ),
      oracleRateProvider.overrideWith((ref) => 1.0),
      businessSearchProvider.overrideWith((ref) => _InertSearchNotifier()),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        restorationScopeId: 'shell-test',
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            disableAnimations: reduceMotion,
          ),
          child: const MainWrapper(),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

int _tab(WidgetTester tester) => tester
    .widget<PremiumBottomNav>(find.byType(PremiumBottomNav))
    .selectedIndex;

Future<void> _select(WidgetTester tester, int index) async {
  tester
      .widget<PremiumBottomNav>(find.byType(PremiumBottomNav))
      .onItemSelected
      .call(index);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _openChatSearch(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('inbox_search_button')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

/// True when the app used the back, false when it was left to the phone.
Future<bool> _back(WidgetTester tester) async {
  final used = await tester.binding.handlePopRoute();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  return used;
}

void main() {
  testWidgets(
    'restore only the last top-level tab for the same signed-in member',
    (tester) async {
      final session = _Session();
      await _pumpShell(tester, session: session);
      await _select(tester, 1);
      await tester.restartAndRestore();
      await tester.pump(const Duration(milliseconds: 600));
      expect(_tab(tester), 1);
      await _select(tester, 2);
      session.id = 'next';
      await tester.restartAndRestore();
      await tester.pump(const Duration(milliseconds: 600));
      expect(_tab(tester), 0);
    },
  );

  testWidgets('from Chat and from Marketplace, Back goes Home, then leaves', (
    tester,
  ) async {
    await _pumpShell(tester);
    for (final tab in [1, 2]) {
      await _select(tester, tab);
      expect(_tab(tester), tab);
      expect(await _back(tester), isTrue);
      expect(_tab(tester), 0);
    }
    expect(await _back(tester), isFalse, reason: 'Home leaves the app');
  });

  testWidgets('an open chat search closes first, then Back goes Home', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _select(tester, 1);
    await _openChatSearch(tester);
    final searching = find.byType(FriendsHubScreen);
    expect(
      tester
          .widgetList<AzBackLayer>(
            find.descendant(of: searching, matching: find.byType(AzBackLayer)),
          )
          .any((l) => l.active),
      isTrue,
    );

    expect(await _back(tester), isTrue);
    expect(_tab(tester), 1, reason: 'the first back only closed the search');
    expect(await _back(tester), isTrue);
    expect(_tab(tester), 0);
  });

  testWidgets('a search left open on Chat does not hold Home', (tester) async {
    await _pumpShell(tester);
    await _select(tester, 1);
    await _openChatSearch(tester);
    await _select(tester, 0);
    expect(await _back(tester), isFalse);
  });

  testWidgets('the settings drawer and the + launcher close first', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _select(tester, 1);

    final drawer = tester.widget<AzRevealDrawer>(find.byType(AzRevealDrawer));
    drawer.controller.open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(drawer.controller.isOpen, isTrue);
    expect(await _back(tester), isTrue);
    expect(drawer.controller.isOpen, isFalse);
    expect(_tab(tester), 1);

    final plus = tester
        .widget<PlusActionLauncher>(find.byType(PlusActionLauncher))
        .controller;
    plus.open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(await _back(tester), isTrue);
    expect(plus.isOpen, isFalse);
    expect(_tab(tester), 1);
  });
}
