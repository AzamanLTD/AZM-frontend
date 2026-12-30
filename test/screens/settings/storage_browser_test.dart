import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/services/sticker_delivery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'browser storage never measures phone files and keeps picture choices',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        ChatPicturesNotifier.kKey: 'wifiOnly',
        UseLessDataNotifier.kKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final reads = <String>[];
      await tester.binding.setSurfaceSize(const Size(360, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((_) => ThemeProvider()),
            phoneStorageOwnerProvider.overrideWith((_) {
              reads.add('owner');
              return 'member';
            }),
            phoneStorageProvider.overrideWith((_) async {
              reads.add('files');
              throw StateError('Phone storage unavailable');
            }),
            stickerPackStorageProvider.overrideWith((_) async {
              reads.add('stickers');
              return {};
            }),
          ],
          child: const MaterialApp(home: StorageScreen.browser()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Your browser manages cached files'),
        findsOneWidget,
      );
      for (final title in [
        'Try again',
        'Clear',
        'Clear saved pictures',
        'Manage sticker packs',
        'Use less data',
        'Wi-Fi only',
        'We could not measure what is on this phone.',
      ]) {
        expect(find.text(title), findsNothing);
      }
      expect(find.text('They load on their own.'), findsOneWidget);
      expect(prefs.getString(ChatPicturesNotifier.kKey), 'wifiOnly');
      await tester.tap(find.text('Tap to load'));
      await tester.pumpAndSettle();
      expect(find.text('Tap a picture to load it.'), findsOneWidget);
      expect(prefs.getString(ChatPicturesNotifier.kKey), 'off');
      await tester.tap(find.text('Automatic'));
      await tester.pumpAndSettle();
      expect(prefs.getString(ChatPicturesNotifier.kKey), 'always');
      expect(prefs.getBool(UseLessDataNotifier.kKey), isTrue);
      expect(reads, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
