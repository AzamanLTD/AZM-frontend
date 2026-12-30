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

class _Downloads extends StickerDownloads {
  _Downloads() : super(() {});
  final choices = <String, StickerStorageInfo>{
    'boys-club': (enabled: true, bytes: 1025),
    'resistance-dog': (enabled: true, bytes: 4096),
  };
  int checks = 0;

  @override
  Future<StickerPackStorage> inspectPacks() async => {...choices};

  @override
  void checkForUpdates() => checks++;

  @override
  Future<bool> configure(bool allow, {String? packId}) async {
    for (final id in choices.keys.toList()) {
      if (packId != null && packId != id) continue;
      choices[id] = (enabled: allow, bytes: 0);
    }
    return true;
  }
}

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
    'manage one download, check for updates and resume independently',
    (tester) async {
      final downloads = _Downloads();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stickerDownloadsProvider.overrideWithValue(downloads),
            installChatStickersProvider.overrideWith((_) async => true),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SizedBox(width: 320, child: StickerStorage())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sticker downloads · 6 KB'), findsOneWidget);
      expect(find.text('Boys Club · 2 KB'), findsOneWidget);
      expect(find.text('Resistance Dog · 4 KB'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sticker-remove-boys-club')));
      await tester.pumpAndSettle();
      expect(find.text('Sticker downloads · 4 KB'), findsOneWidget);
      expect(find.text('Boys Club · 0 KB'), findsOneWidget);
      expect(find.text('Resistance Dog · 4 KB'), findsOneWidget);
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(downloads.checks, 1);
      expect(downloads.choices['boys-club']?.enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey('sticker-resume-boys-club')));
      await tester.pumpAndSettle();
      expect(downloads.choices['boys-club']?.enabled, isTrue);
      expect(downloads.choices['resistance-dog'], (enabled: true, bytes: 4096));
      await tester.tap(find.text('Remove downloads'));
      await tester.pumpAndSettle();
      expect(find.text('Downloads paused.'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('sticker-resume-resistance-dog')),
      );
      await tester.pumpAndSettle();
      expect(downloads.choices['boys-club']?.enabled, isFalse);
      expect(downloads.choices['resistance-dog']?.enabled, isTrue);
      expect(find.text('Check for updates'), findsOneWidget);
    },
  );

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
            stickerPackStorageProvider.overrideWith(
              (_) async => {
                'boys-club': (enabled: false, bytes: 0),
                'resistance-dog': (enabled: false, bytes: 0),
              },
            ),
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
