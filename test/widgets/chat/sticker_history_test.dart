import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter/services.dart';
import 'package:azaman/services/sticker_delivery.dart';
import 'package:azaman/services/sticker_history.dart';
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Session extends AuthProvider {
  String member = 'one';

  @override
  User get user => User(
    id: member,
    username: member,
    email: 'member@example.com',
    token: 'token',
    role: 'USER',
    availableBalance: 0,
  );

  void switchMember() {
    member = 'two';
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('only active stickers have a bundled still preview', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    expect(
      manifest.listAssets().where(
        (p) => p.startsWith('assets/stickers/previews/'),
      ),
      unorderedEquals(
        chatStickers.keys.map(
          (path) => path
              .replaceFirst('/packs/', '/previews/')
              .replaceFirst('.tgs', '.png'),
        ),
      ),
    );
  });
  test(
    'member history is bounded, deduplicated, filtered and isolated',
    () async {
      SharedPreferences.setMockInitialValues({});
      final paths = chatStickers.keys.toSet();
      final a = StickerHistory('a', paths);
      for (final path in paths.take(21)) {
        await a.remember(path);
      }
      await a.remember(paths.first);
      await a.remember(paths.first);
      await a.toggle(paths.last);
      await a.toggle('retired');
      final restored = StickerHistory('a', paths);
      await restored.load();
      expect(restored.recent.length, 16);
      expect(restored.recent.first, paths.first);
      expect(restored.recent.toSet().length, 16);
      expect(restored.favourites, [paths.last]);
      final b = StickerHistory('b', paths);
      await b.load();
      expect(b.recent, isEmpty);
      expect(b.favourites, isEmpty);
      await restored.toggle(paths.last);
      expect(restored.favourites, isEmpty);
    },
  );
  test('invalid recents do not erase saved favourites on edit', () async {
    SharedPreferences.setMockInitialValues({
      'chat.stickers.one.recent': 'invalid',
      'chat.stickers.one.favourites': <String>['a'],
    });
    final history = StickerHistory('one', {'a', 'b'});
    await history.load();
    await history.toggle('b');
    final restored = StickerHistory('one', {'a', 'b'});
    await restored.load();
    expect(restored.recent, isEmpty);
    expect(restored.favourites, ['b', 'a']);
  });

  testWidgets('changing member closes the picker and its preview', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _Session();
    final sent = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith((_) => auth)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => StickerSheet(
                    onStickerSelected: (path, _) => sent.add(path),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.longPress(find.byTooltip('Send Big kiss sticker'));
    await tester.pump();
    expect(find.byTooltip('Add to favourites'), findsOneWidget);
    auth.switchMember();
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('Add to favourites'), findsNothing);
    expect(find.byType(StickerSheet), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('hold and slide previews the second sticker without sending', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final sent = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: StickerSheet(onStickerSelected: (p, _) => sent.add(p)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final first = find.byTooltip('Send Laughing till I cry sticker');
    final second = find.byTooltip('Send Big kiss sticker');
    final start = tester.getCenter(first);
    final end = tester.getCenter(second);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(find.byTooltip('Add to favourites'), findsOneWidget);
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.tap(find.byTooltip('Add to favourites'));
    await tester.pump();
    await tester.tap(find.text('Favourites'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(second, findsOneWidget);
    expect(first, findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets(
    'storage control keeps the imported packs available without sending',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sent = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((_) => _Session()),
            installChatStickersProvider.overrideWith((_) async => false),
            stickerStorageInfoProvider.overrideWith(
              (_) async => (enabled: false, bytes: 0),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: StickerSheet(
                onStickerSelected: (path, _) => sent.add(path),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Storage'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.text('Downloads paused.'), findsOneWidget);
      expect(find.text('Resume downloads'), findsOneWidget);
      expect(find.text('Remove downloads'), findsNothing);
      expect(find.text('Boys Club'), findsOneWidget);
      expect(find.text('Resistance Dog'), findsOneWidget);
      expect(sent, isEmpty);
    },
  );
}
