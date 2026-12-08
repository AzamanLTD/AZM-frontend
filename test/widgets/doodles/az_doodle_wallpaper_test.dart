// The doodle wallpaper (owner direction, 8 Dec 2026): a distinct pack per
// page, seasons by date, never interactive, off with ambient effects off or
// high contrast — and captures of every pack on both tones.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

Future<void> _loadFace(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
}

void main() {
  group('seasons', () {
    test('Christmas runs 1 Dec to 6 Jan', () {
      expect(doodleSeasonFor(DateTime(2026, 12, 1)), DoodleSeason.christmas);
      expect(doodleSeasonFor(DateTime(2027, 1, 6)), DoodleSeason.christmas);
      expect(doodleSeasonFor(DateTime(2027, 1, 7)), DoodleSeason.none);
      expect(doodleSeasonFor(DateTime(2026, 11, 30)), DoodleSeason.none);
    });
    test('Independence Day week and Halloween', () {
      expect(doodleSeasonFor(DateTime(2027, 3, 6)), DoodleSeason.independence);
      expect(doodleSeasonFor(DateTime(2027, 3, 8)), DoodleSeason.none);
      expect(doodleSeasonFor(DateTime(2027, 10, 31)), DoodleSeason.halloween);
      expect(doodleSeasonFor(DateTime(2027, 10, 24)), DoodleSeason.none);
    });
  });

  group('packs', () {
    test('every page has its own pack', () {
      final home = doodlePack(DoodlePage.home);
      final chat = doodlePack(DoodlePage.chat);
      final market = doodlePack(DoodlePage.marketplace);
      String words(List<DoodleGlyph> p) =>
          p.whereType<DoodleWord>().map((w) => w.word).join(',');
      expect(words(home), contains('USDC'));
      expect(words(home), contains('Susu'));
      expect(words(chat), contains('Sent'));
      for (final v in ['Eat', 'Shop', 'Stay', 'Ride', 'Fuel']) {
        expect(words(market), contains(v));
      }
      expect(words(home), isNot(equals(words(chat))));
      expect(words(chat), isNot(equals(words(market))));
    });
    test('the brand mark is in every pack; USDC is letters, not a logo', () {
      for (final p in DoodlePage.values) {
        expect(doodlePack(p).whereType<DoodleMark>(), isNotEmpty);
      }
    });
  });

  testWidgets('never takes a tap and says nothing to screen readers', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned.fill(child: GestureDetector(onTap: () => taps++)),
            const Positioned.fill(
              child: AzDoodleWallpaper(
                page: DoodlePage.home,
                ink: Colors.black,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
    expect(find.bySemanticsLabel(RegExp('Azaman|USDC')), findsNothing);
  });

  testWidgets('off when ambient effects are off, or high contrast', (
    tester,
  ) async {
    AzSensory.ambientEnabled = false;
    addTearDown(() => AzSensory.ambientEnabled = true);
    await tester.pumpWidget(
      const MaterialApp(
        home: AzDoodleWallpaper(page: DoodlePage.home, ink: Colors.black),
      ),
    );
    expect(
      find.byType(CustomPaint).evaluate().where((e) {
        final w = e.widget as CustomPaint;
        return w.painter is DoodlePainter;
      }),
      isEmpty,
    );

    AzSensory.ambientEnabled = true;
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(highContrast: true),
          child: AzDoodleWallpaper(page: DoodlePage.home, ink: Colors.black),
        ),
      ),
    );
    expect(
      find.byType(CustomPaint).evaluate().where((e) {
        final w = e.widget as CustomPaint;
        return w.painter is DoodlePainter;
      }),
      isEmpty,
    );
  });

  // Captures: each pack on the upper tone (white in light mode, black in
  // dark mode, owner 8 Dec 2026), thinning out over the bottom 180 dp the
  // way it gives way to the lower tone, plus Christmas.
  const tones = {
    'light': (Color(0xFFFFFFFF), Color(0xFF0E1726)),
    'dark': (Color(0xFF000000), Color(0xFFFFFFFF)),
  };
  for (final page in DoodlePage.values) {
    for (final entry in tones.entries) {
      for (final season in [DoodleSeason.none, DoodleSeason.christmas]) {
        final name = '${page.name}_${entry.key}_${season.name}';
        testWidgets('capture $name', (tester) async {
          await tester.runAsync(() async {
            await _loadFace('Inter', 'assets/fonts/Inter-Variable.ttf');
            await _loadFace(
              'packages/hugeicons_pro/HugeIconsStroke',
              'test/goldens/fonts/hugeicons-stroke.ttf',
            );
          });
          await tester.binding.setSurfaceSize(const Size(390, 420));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          const key = ValueKey('doodle-capture');
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(fontFamily: 'Inter'),
              home: RepaintBoundary(
                key: key,
                child: ColoredBox(
                  color: entry.value.$1,
                  child: AzDoodleWallpaper(
                    page: page,
                    ink: entry.value.$2,
                    season: season,
                    fadeBottom: 180,
                  ),
                ),
              ),
            ),
          );
          await tester.runAsync(() async {
            final b = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(key),
            );
            final img = await b.toImage(pixelRatio: 2);
            final png = (await img.toByteData(format: ImageByteFormat.png))!;
            final dir = Directory('.screenshots/doodles')
              ..createSync(recursive: true);
            await File(
              '${dir.path}/$name.png',
            ).writeAsBytes(png.buffer.asUint8List());
          });
        });
      }
    }
  }
}
