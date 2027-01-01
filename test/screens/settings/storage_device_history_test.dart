import 'dart:async';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _History implements DirectHistory {
  final cleared = <String>[];
  final result = Completer<bool>();
  bool empty = false;

  @override
  Future<({int chats, int messages, int bytes})?> deviceUsage(
    String userId,
  ) async {
    if (userId != 'a') return null;
    return empty
        ? (chats: 0, messages: 0, bytes: 0)
        : (chats: 2, messages: 13, bytes: 2048);
  }

  @override
  Future<bool> clearDeviceHistory(String userId) async {
    cleared.add(userId);
    empty = await result.future;
    return empty;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<ValueNotifier<String?>> open(
    WidgetTester tester,
    _History history,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final owner = ValueNotifier<String?>('a');
    addTearDown(owner.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => ThemeProvider()),
          directHistoryProvider.overrideWithValue(history),
          phoneStorageOwnerProvider.overrideWith((ref) {
            owner.addListener(ref.invalidateSelf);
            ref.onDispose(() => owner.removeListener(ref.invalidateSelf));
            return owner.value;
          }),
          phoneStorageProvider.overrideWith(
            (ref) async =>
                const PhoneStorage(chat: 0, stories: 0, pictures: 0, total: 0),
          ),
        ],
        child: const MaterialApp(home: StorageScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('13 messages in 2 personal chats'), findsOneWidget);
    expect(find.text('2 KB'), findsOneWidget);
    await tapAction(tester);
    return owner;
  }

  testWidgets('only clears confirmed personal texts after explicit consent', (
    tester,
  ) async {
    final history = _History();
    await open(tester, history);
    expect(find.textContaining('transaction records stay'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(history.cleared, isEmpty);

    await tapAction(tester);
    await tester.tap(find.text('Clear offline copies'));
    await tester.pumpAndSettle();
    expect(history.cleared, ['a']);
    expect(find.text('Offline copies cleared.'), findsNothing);
    expect(find.text('13 messages in 2 personal chats'), findsOneWidget);
    history.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Offline copies cleared.'), findsOneWidget);
    expect(find.text('Clear offline messages'), findsNothing);
    expect(
      find.text('No personal chat texts saved on this phone.'),
      findsOneWidget,
    );
  });

  testWidgets('changing accounts invalidates an open clear confirmation', (
    tester,
  ) async {
    final history = _History();
    final owner = await open(tester, history);
    owner.value = 'b';
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear offline copies'));
    await tester.pumpAndSettle();
    expect(history.cleared, isEmpty);
    expect(find.text('13 messages in 2 personal chats'), findsNothing);
    expect(find.text('Clear offline messages'), findsNothing);
  });

  testWidgets('failed removal keeps the measured history available for retry', (
    tester,
  ) async {
    final history = _History();
    await open(tester, history);
    history.result.complete(false);
    await tester.tap(find.text('Clear offline copies'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not clear all offline copies'),
      findsOneWidget,
    );
    expect(find.text('13 messages in 2 personal chats'), findsOneWidget);
    expect(find.text('Clear offline messages'), findsOneWidget);
  });
}

Future<void> tapAction(WidgetTester tester) async {
  final action = find.text('Clear offline messages');
  await Scrollable.ensureVisible(tester.element(action), alignment: .5);
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
  expect(find.text('Clear offline messages?'), findsOneWidget);
}
