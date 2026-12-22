import 'dart:convert';
import 'dart:ui' as ui;
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('each bundled sticker contains real artwork', () async {
    for (final path in personalStickers.keys) {
      if (path.endsWith('.json')) {
        final data = jsonDecode(await rootBundle.loadString(path));
        expect(data['layers'], isNotEmpty);
        expect(data['layers'][0]['shapes'], isNotEmpty);
        expect(data['assets'], isEmpty);
        expect(data['op'], greaterThan(data['ip'] as num));
      } else {
        final bytes = await rootBundle.load(path);
        final codec = await ui.instantiateImageCodec(
          Uint8List.sublistView(bytes),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, greaterThanOrEqualTo(128));
        frame.image.dispose();
        codec.dispose();
      }
    }
  });

  testWidgets('unlisted paths cannot load a bundled image', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: PersonalSticker('assets/private.png')),
        ),
      ),
    );
    expect(find.text('Sticker unavailable'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('picker returns one animation and honours reduced motion', (
    tester,
  ) async {
    final selected = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) => StickerSheet(
                    onStickerSelected: (path, animated) {
                      expect(animated, isTrue);
                      selected.add(path);
                    },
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
    await tester.pumpAndSettle();
    await tester.tap(find.text('Animated'));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<LottieBuilder>(find.byType(LottieBuilder)).length,
      4,
    );
    for (final item in tester.widgetList<LottieBuilder>(
      find.byType(LottieBuilder),
    )) {
      expect(item.animate, isFalse);
    }
    await tester.tap(find.byTooltip('Send Love sticker'));
    await tester.pumpAndSettle();
    expect(selected, ['assets/stickers/animated/heart.json']);
    expect(find.byType(StickerSheet), findsNothing);
  });
}
