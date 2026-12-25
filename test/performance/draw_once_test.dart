// Decoration that is costly to draw is drawn once and then shown as a picture.
//
// Impeller keeps no raster cache, so a painter that runs, or a drawing that
// stays a drawing, is paid for on every frame. These tests fail when the
// wallpaper, a card's print or the pouch goes back to that, and when the
// wallet finish stops being one repeated tile.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/theme/print_field.dart';
import 'package:azaman/theme/wallet_grain_tile.dart';
import 'package:azaman/theme/wallet_material.dart';
import 'package:azaman/visual/az_still.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/home/azaman_card_face.dart';
import 'package:azaman/widgets/home/wallet_pocket_surface.dart';

RenderAzStill _still(WidgetTester tester, [Finder? within]) =>
    tester.renderObject<RenderAzStill>(
      within == null
          ? find.byType(AzStill)
          : find.descendant(of: within, matching: find.byType(AzStill)),
    );

class _Dots extends CustomPainter {
  const _Dots();
  @override
  void paint(Canvas canvas, Size size) {
    for (double y = 4; y < size.height - 4; y += 7) {
      for (double x = 4; x < size.width - 4; x += 7) {
        canvas.drawCircle(Offset(x, y), 1.6, Paint());
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) => false;
}

class _Counter extends CustomPainter {
  _Counter(this.colour, this.draws);
  final Color colour;
  final List<Size> draws;
  @override
  void paint(Canvas canvas, Size size) {
    draws.add(size);
    canvas.drawRect(Offset.zero & size, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_Counter old) => old.colour != colour;
}

Widget _box(Widget child, {double width = 200, double height = 100}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(width: width, height: height, child: child),
      ),
    );

void main() {
  group('a still picture', () {
    testWidgets('is drawn once, however often its parent rebuilds', (
      tester,
    ) async {
      final draws = <Size>[];
      Widget page() => _box(
        AzStill(child: CustomPaint(painter: _Counter(Colors.red, draws))),
      );
      await tester.pumpWidget(page());
      for (var i = 0; i < 20; i++) {
        await tester.pumpWidget(page());
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(draws, hasLength(1));
      expect(_still(tester).showsPicture, isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('is drawn again for a new colour or size', (tester) async {
      final draws = <Size>[];
      Widget page(Color colour, double width) => _box(
        AzStill(child: CustomPaint(painter: _Counter(colour, draws))),
        width: width,
      );
      await tester.pumpWidget(page(Colors.red, 200));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(page(Colors.blue, 200));
      expect(draws, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(page(Colors.blue, 240));
      expect(draws, hasLength(3));
      expect(draws.last.width, 240);
      expect(_still(tester).showsPicture, isTrue);
    });

    testWidgets('is drawn live while it folds, then becomes a picture', (
      tester,
    ) async {
      final draws = <Size>[];
      Widget page(double height) => _box(
        AzStill(child: CustomPaint(painter: _Counter(Colors.red, draws))),
        height: height,
      );
      await tester.pumpWidget(page(100));
      for (var h = 99; h > 80; h--) {
        await tester.pumpWidget(
          page(h.toDouble()),
          duration: const Duration(milliseconds: 16),
        );
      }
      expect(_still(tester).showsPicture, isFalse);
      await tester.pumpAndSettle();
      expect(_still(tester).showsPicture, isTrue);
      final settled = draws.length;
      await tester.pump(const Duration(seconds: 1));
      expect(draws, hasLength(settled));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('looks the same as the drawing it replaces', (tester) async {
      Future<ByteData> shot(bool still) async {
        const key = ValueKey('shot');
        const drawing = CustomPaint(painter: _Gradient());
        await tester.pumpWidget(
          _box(
            RepaintBoundary(
              key: key,
              child: still ? const AzStill(child: drawing) : drawing,
            ),
          ),
        );
        return _pixels(tester, find.byKey(key), 3);
      }

      expect(_worst(await shot(true), await shot(false)), lessThanOrEqualTo(2));
    });

    testWidgets('is as crisp when it starts between two screen pixels', (
      tester,
    ) async {
      Future<ByteData> shot(bool still) async {
        const key = ValueKey('shot');
        const drawing = CustomPaint(painter: _Dots());
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(
              key: key,
              child: Padding(
                // Half and a third of a screen pixel at three to one.
                padding: const EdgeInsets.fromLTRB(
                  20 + .5 / 3,
                  10 + 1 / 9,
                  0,
                  0,
                ),
                child: still ? const AzStill(child: drawing) : drawing,
              ),
            ),
          ),
        );
        return _pixels(tester, find.byKey(key), 3);
      }

      final picture = await shot(true);
      expect(_still(tester).showsPicture, isTrue);
      expect(_worst(picture, await shot(false)), lessThanOrEqualTo(12));
    });
  });

  group('a picture the phone may have lost', () {
    void leave(WidgetTester tester) => tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    void comeBack(WidgetTester tester) => tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    testWidgets('is drawn again, once, when the app comes back', (
      tester,
    ) async {
      final draws = <Size>[];
      await tester.pumpWidget(
        _box(AzStill(child: CustomPaint(painter: _Counter(Colors.red, draws)))),
      );
      expect(draws, hasLength(1));
      leave(tester);
      comeBack(tester);
      await tester.pump(const Duration(milliseconds: 16));
      expect(draws, hasLength(2));
      expect(_still(tester).showsPicture, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(draws, hasLength(2));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('is kept while the app is only covered for a moment', (
      tester,
    ) async {
      final draws = <Size>[];
      await tester.pumpWidget(
        _box(AzStill(child: CustomPaint(painter: _Counter(Colors.red, draws)))),
      );
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 16));
      expect(draws, hasLength(1));
    });

    testWidgets('is let go on low memory; a hidden tab draws it when shown', (
      tester,
    ) async {
      final shown = <Size>[];
      final hidden = <Size>[];
      const other = ValueKey('other tab');
      Widget page({required bool offstage}) => Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            SizedBox(
              width: 80,
              height: 80,
              child: AzStill(
                child: CustomPaint(painter: _Counter(Colors.red, shown)),
              ),
            ),
            Offstage(
              offstage: offstage,
              child: SizedBox(
                width: 80,
                height: 80,
                child: AzStill(
                  key: other,
                  child: CustomPaint(painter: _Counter(Colors.blue, hidden)),
                ),
              ),
            ),
          ],
        ),
      );
      RenderAzStill tab() => tester.renderObject<RenderAzStill>(
        find.byKey(other, skipOffstage: false),
      );
      await tester.pumpWidget(page(offstage: false));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(page(offstage: true));
      expect(tab().showsPicture, isTrue);

      tester.binding.handleMemoryPressure();
      await tester.pump(const Duration(seconds: 1));
      expect(shown, hasLength(2));
      expect(hidden, hasLength(1));
      expect(tab().showsPicture, isFalse);

      await tester.pumpWidget(page(offstage: false));
      expect(hidden, hasLength(2));
      expect(tab().showsPicture, isTrue);
    });

    testWidgets('the wallet finish gets a new tile too', (tester) async {
      ui.ImageShader tile() => WalletGrainTile.shader(
        WalletMaterial.carbonLeather,
        ink: Colors.black,
        pixelRatio: 3,
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: PrintField(
            material: WalletMaterial.carbonLeather,
            child: SizedBox.expand(),
          ),
        ),
      );
      final before = tile();
      expect(identical(tile(), before), isTrue);
      leave(tester);
      comeBack(tester);
      final finish = tester.renderObject(
        find.descendant(
          of: find.byType(PrintField),
          matching: find.byType(CustomPaint),
        ),
      );
      expect(finish.debugNeedsPaint, isTrue);
      await tester.pump(const Duration(milliseconds: 16));
      expect(identical(tile(), before), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the wallpaper is not drawn again while a page scrolls', (
    tester,
  ) async {
    Widget page(Color ink, double height) => MaterialApp(
      home: SingleChildScrollView(
        child: Column(
          children: [
            SizedBox(
              height: height,
              child: AzDoodleWallpaper(
                page: DoodlePage.home,
                ink: ink,
                season: DoodleSeason.none,
                fadeBottom: 120,
              ),
            ),
            const SizedBox(height: 1500),
          ],
        ),
      ),
    );
    await tester.pumpWidget(page(Colors.black, 400));
    final wallpaper = _still(tester);
    expect(wallpaper.showsPicture, isTrue);
    expect(wallpaper.debugDrawCount, 1);

    final finger = await tester.startGesture(const Offset(200, 500));
    for (var i = 0; i < 15; i++) {
      await finger.moveBy(const Offset(0, -10));
      await tester.pumpWidget(
        page(Colors.black, 400),
        duration: const Duration(milliseconds: 16),
      );
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(wallpaper.debugDrawCount, 1);

    await tester.pumpWidget(page(Colors.white, 400));
    expect(wallpaper.debugDrawCount, 2, reason: 'a new theme');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(page(Colors.white, 440));
    expect(wallpaper.debugDrawCount, 3, reason: 'a new size');
  });

  testWidgets('a card and the pouch are pictures', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            SizedBox(
              width: 340,
              height: 180,
              child: AzamanCardSurface(
                variant: BalanceCardVariant.night,
                radius: 20,
                child: SizedBox.expand(),
              ),
            ),
            SizedBox(
              width: 340,
              height: 160,
              child: WalletPocketSurface(mouthY: 8, dark: true),
            ),
          ],
        ),
      ),
    );
    expect(_still(tester, find.byType(AzamanCardSurface)).showsPicture, isTrue);
    expect(
      _still(tester, find.byType(WalletPocketSurface)).showsPicture,
      isTrue,
    );
  });

  group('the wallet finish', () {
    for (final material in [
      WalletMaterial.carbonLeather,
      WalletMaterial.tanLeather,
    ]) {
      for (final ratio in [1.0, 2.0, 2.625, 2.75, 3.0]) {
        testWidgets('${material.label} at $ratio matches mark by mark', (
          tester,
        ) async {
          tester.view.devicePixelRatio = ratio;
          tester.view.physicalSize = const Size(320, 480) * ratio;
          addTearDown(tester.view.reset);
          Future<ByteData> shot(Widget field) async {
            const key = ValueKey('shot');
            await tester.pumpWidget(
              MaterialApp(
                home: RepaintBoundary(
                  key: key,
                  child: ColoredBox(color: Colors.white, child: field),
                ),
              ),
            );
            return _pixels(tester, find.byKey(key), ratio);
          }

          final tiled = await shot(
            PrintField(material: material, child: const SizedBox.expand()),
          );
          final marks = await shot(
            CustomPaint(
              painter: _Marks(material),
              child: const SizedBox.expand(),
            ),
          );
          // The marks are under 5% ink: a few levels of 255 at most. At an
          // odd ratio a mark may sit a fraction of a pixel to one side.
          expect(_worst(tiled, marks), lessThanOrEqualTo(6));
          expect(_ink(tiled), closeTo(_ink(marks), _ink(marks) * .08));
          expect(_ink(tiled), greaterThan(0));
        });
      }
    }

    testWidgets('is one rectangle, however long the page is', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SingleChildScrollView(
            child: PrintField(
              key: ValueKey('finish'),
              material: WalletMaterial.carbonLeather,
              child: SizedBox(height: 6000, width: 390),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('finish')),
        paintsExactlyCountTimes(#drawRect, 1),
      );
      expect(
        find.byKey(const ValueKey('finish')),
        paintsExactlyCountTimes(#drawLine, 0),
      );
    });

    test('a tile ends on a whole pixel', () {
      for (final ratio in [1.0, 1.5, 2.0, 2.625, 2.75, 2.8125, 3.0, 3.5]) {
        for (final pitch in [6.0, 9.0]) {
          final side = WalletGrainTile.steps(pitch, ratio) * pitch * ratio;
          expect((side - side.round()).abs(), lessThan(.05));
        }
      }
    });
  });
}

/// The finish as it was drawn before the tile: one call for every mark.
class _Marks extends CustomPainter {
  const _Marks(this.material);
  final WalletMaterial material;
  @override
  void paint(Canvas canvas, Size size) {
    final carbon = material == WalletMaterial.carbonLeather;
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..color = Colors.black.withValues(alpha: carbon ? .045 : .023);
    final pitch = carbon ? 6.0 : 9.0;
    for (var y = 2.0; y < size.height; y += pitch) {
      for (var x = 2.0; x < size.width; x += pitch) {
        if (carbon) {
          canvas.drawLine(Offset(x, y), Offset(x + 1.5, y + 1.5), pen);
        } else {
          canvas.drawCircle(Offset(x, y), .7, pen);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Marks old) => false;
}

class _Gradient extends CustomPainter {
  const _Gradient();
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF102030), Color(0xFF80C0FF)],
        ).createShader(rect),
    );
    canvas.drawCircle(rect.center, 20, Paint()..color = Colors.orange);
  }

  @override
  bool shouldRepaint(_Gradient old) => false;
}

Future<ByteData> _pixels(
  WidgetTester tester,
  Finder finder, [
  double ratio = 1,
]) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(finder);
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!;
  }))!;
}

/// The largest difference in any channel of any pixel.
int _worst(ByteData a, ByteData b) {
  expect(a.lengthInBytes, b.lengthInBytes);
  var worst = 0;
  for (var i = 0; i < a.lengthInBytes; i++) {
    final d = (a.getUint8(i) - b.getUint8(i)).abs();
    if (d > worst) worst = d;
  }
  return worst;
}

/// How much darker than white the picture is, summed over its red channel.
double _ink(ByteData a) {
  var sum = 0.0;
  for (var i = 0; i < a.lengthInBytes; i += 4) {
    sum += 255 - a.getUint8(i);
  }
  return sum;
}
