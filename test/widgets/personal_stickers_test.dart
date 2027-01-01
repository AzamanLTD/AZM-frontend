import 'dart:convert';
import 'dart:io';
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

  test('all 47 compressed motion stickers decode with actual layers', () async {
    final packs = chatStickers.keys.where((s) => s.endsWith('.tgs'));
    expect(packs, hasLength(47));
    for (final path in packs) {
      final data = await rootBundle.load(path);
      final animation = await LottieComposition.decodeGZip(
        Uint8List.sublistView(data),
      );
      expect(animation!.layers, isNotEmpty, reason: path);
      expect(animation.duration, greaterThan(Duration.zero));
      final drawable = LottieDrawable(animation);
      for (final progress in [0.0, 0.5, 0.9]) {
        final recorder = ui.PictureRecorder();
        drawable.setProgress(progress);
        drawable.draw(
          Canvas(recorder),
          const Rect.fromLTWH(0, 0, 80, 80),
          fit: BoxFit.contain,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(80, 80);
        final pixels = await image.toByteData();
        if (progress == 0.5) {
          expect(
            pixels!.buffer.asUint8List().any((b) => b != 0),
            isTrue,
            reason: path,
          );
        }
        image.dispose();
        picture.dispose();
      }
    }
  });

  testWidgets(
    'a cached picker tile defers its animation until visible and reuses it across drags',
    (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 120,
                child: ListView(
                  controller: scroll,
                  children: const [
                    SizedBox(height: 170),
                    PersonalSticker(
                      'assets/stickers/packs/BoysClub-01.tgs',
                      pickerTile: true,
                      size: 72,
                    ),
                    SizedBox(height: 200),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      final tile = find.byType(PersonalSticker, skipOffstage: false);
      final player = find.byType(LottieBuilder, skipOffstage: false);
      expect(tile, findsOneWidget);
      expect(find.byType(Image, skipOffstage: false), findsOneWidget);
      expect(player, findsNothing);
      scroll.jumpTo(160);
      await t.pump();
      await t.pump();
      final element = t.element(player);
      expect(t.widget<LottieBuilder>(player).animate, isTrue);
      scroll.jumpTo(0);
      await t.pump();
      await t.pump();
      expect(t.element(player), same(element));
      expect(t.widget<LottieBuilder>(player).animate, isFalse);
    },
  );

  testWidgets('a cached sticker stops outside the list and resumes on return', (
    t,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 160,
              child: ListView(
                controller: scroll,
                children: const [
                  PersonalSticker('assets/stickers/packs/BoysClub-01.tgs'),
                  SizedBox(height: 600),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    bool playing() =>
        t
            .widget<LottieBuilder>(
              find.byType(LottieBuilder, skipOffstage: false),
            )
            .animate ==
        true;
    expect(playing(), isTrue);
    // It stays on screen throughout this small drag, but the list gets
    // the frame budget until the finger is released.
    final drag = await t.startGesture(t.getCenter(find.byType(ListView)));
    await drag.moveBy(const Offset(0, -32));
    await t.pump();
    await t.pump();
    expect(playing(), isFalse);
    await drag.up();
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(playing(), isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(playing(), isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(playing(), isTrue);
    scroll.jumpTo(170);
    await t.pump();
    await t.pump();
    expect(playing(), isFalse);
    scroll.jumpTo(0);
    await t.pump();
    await t.pump();
    expect(playing(), isTrue);
  });

  testWidgets('reduced motion freezes both packs on their visible midpoint', (
    t,
  ) async {
    await t.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Column(
              children: [
                PersonalSticker('assets/stickers/packs/BoysClub-30.tgs'),
                PersonalSticker('assets/stickers/packs/ResistanceDog-25.tgs'),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pump();
    final stickers = t.widgetList<LottieBuilder>(find.byType(LottieBuilder));
    expect(stickers, hasLength(2));
    for (final sticker in stickers) {
      expect(sticker.animate, isFalse);
      expect(sticker.controller?.value, .5);
    }
  });

  testWidgets('a sticker taken out of a pack says so, and names say what is '
      'shown', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: PersonalSticker('assets/stickers/packs/BoysClub-12.tgs'),
        ),
      ),
    );
    expect(find.text('Sticker unavailable'), findsOneWidget);
    final names = chatStickers.values.toList();
    expect(names.toSet(), hasLength(names.length));
    expect(names.where((n) => n.contains(RegExp(r'\d'))), isEmpty);
  });

  test('retired artwork stays in the archive and out of the app', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();
    expect(chatStickers.keys, hasLength(47));
    for (final path in personalStickers.keys) {
      expect(assets, isNot(contains(path)));
      expect(chatStickers, isNot(contains(path)));
      if (path.endsWith('.json')) {
        final data = jsonDecode(await File(path).readAsString());
        expect(data['layers'], isNotEmpty);
        expect(data['layers'][0]['shapes'], isNotEmpty);
        expect(data['assets'], isEmpty);
        expect(data['op'], greaterThan(data['ip'] as num));
      } else {
        final bytes = await File(path).readAsBytes();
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
    expect(stickerTabs.keys, ['Boys Club', 'Resistance Dog']);
    expect(find.text('Animated'), findsNothing);
    expect(find.byTooltip('Send Hello sticker'), findsNothing);
    await tester.tap(find.text('Resistance Dog'));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<LottieBuilder>(find.byType(LottieBuilder)).length,
      greaterThanOrEqualTo(4),
    );
    for (final item in tester.widgetList<LottieBuilder>(
      find.byType(LottieBuilder),
    )) {
      expect(item.animate, isFalse);
    }
    await tester.tap(find.byTooltip('Send Ha ha sticker'));
    await tester.pumpAndSettle();
    expect(selected, ['assets/stickers/packs/ResistanceDog-01.tgs']);
    expect(find.byType(StickerSheet), findsNothing);
  });
}
