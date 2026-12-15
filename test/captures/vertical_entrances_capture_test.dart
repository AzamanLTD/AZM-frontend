// Captures each vertical's entrance hero as a PNG for design review. Not a
// golden comparison; only runs when AZ_CAPTURE is set. Output directory:
// AZ_CAPTURE_DIR. Text uses the test font, so only shapes are meaningful.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:azaman/visual/az_tier.dart';

void main() {
  final dir = Platform.environment['AZ_CAPTURE_DIR'];
  final on = Platform.environment.containsKey('AZ_CAPTURE') && dir != null;
  for (final v in PortholeVertical.values) {
    for (final dark in [false, true]) {
      testWidgets('capture ${v.name} ${dark ? 'dark' : 'light'}', (t) async {
        await t.binding.setSurfaceSize(const Size(360, 140));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final key = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            home: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: dark ? const Color(0xFF0B0D12) : Colors.white,
                child: VerticalEntranceHero(
                  vertical: v,
                  isDark: dark,
                  tier: AzTier.still,
                  ink: dark ? Colors.white : Colors.black,
                  mutedInk: Colors.grey,
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(seconds: 2));
        await t.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 3);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          Directory(dir!).createSync(recursive: true);
          File(
            '$dir/${v.name}-${dark ? 'dark' : 'light'}.png',
          ).writeAsBytesSync(data!.buffer.asUint8List());
        });
      }, skip: !on);
    }
  }
}
