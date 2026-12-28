import 'dart:io';
import 'dart:ui' as ui;
import 'package:azaman/storefront/widgets/fuel_pump_journey.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import '../goldens/golden_harness.dart';
import 'fuel_presentation_test.dart' show station;

void main() {
  setUpAll(loadGoldenFonts);
  testWidgets(
    'studio reveals each pump layout while customers confirm the station',
    (t) async {
      Future<void> show(String layout, {required bool preview}) => t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FuelPumpJourney(
                design: StorePresentation.fromExperience({
                  'presentation': {
                    'version': 1,
                    'template': layout,
                    'heading': '',
                    'selection': [],
                    'palette': 'forest',
                    'media': 'square',
                    'density': 'airy',
                    'showDescription': true,
                  },
                }, 'FUEL')!,
                brand: const Color(0xff189653),
                branches: [station('Accra', 'Airport').place],
                retry: () {},
                previewStation: preview,
              ),
            ),
          ),
        ),
      );
      await show('pump_board', preview: true);
      expect(find.text('Enter the number on your pump'), findsOneWidget);
      await show('pump_ticket', preview: true);
      expect(find.text('Which fuel do you need?'), findsOneWidget);
      expect(find.text('Enter the number on your pump'), findsNothing);
      await show('pump_ticket', preview: false);
      expect(find.text('Confirm your station'), findsOneWidget);
      expect(find.text('Which fuel do you need?'), findsNothing);
    },
  );
  for (final layout in ['pump_board', 'pump_ticket']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$layout at $scale confirms branch, number, requested grade and amount',
        (t) async {
          final key = GlobalKey();
          await t.binding.setSurfaceSize(Size(scale == 1 ? 390 : 320, 844));
          addTearDown(() => t.binding.setSurfaceSize(null));
          await t.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                fontFamily: kGoldenFontFamily,
                brightness: scale == 1 ? Brightness.light : Brightness.dark,
              ),
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(scale == 1 ? 390 : 320, 844),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: RepaintBoundary(
                      key: key,
                      child: FuelPumpJourney(
                        design: StorePresentation.fromExperience({
                          'presentation': {
                            'version': 1,
                            'template': layout,
                            'heading': '',
                            'selection': [],
                            'palette': 'forest',
                            'media': 'square',
                            'density': 'airy',
                            'showDescription': true,
                          },
                        }, 'FUEL'),
                        brand: const Color(0xff189653),
                        branches: [
                          station('Accra', 'Airport').place,
                          station('Accra', 'Osu').place,
                          station('Accra', 'Closed', active: false).place,
                        ],
                        retry: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          Future<void> shot(String name) async {
            if (!const bool.fromEnvironment('STORE_CAPTURE')) return;
            await t.runAsync(() async {
              final img =
                  await (key.currentContext!.findRenderObject()!
                          as RenderRepaintBoundary)
                      .toImage();
              final data = await img.toByteData(format: ui.ImageByteFormat.png);
              final file = File(
                '.screenshots/templates/$layout-$name-$scale.png',
              );
              await file.parent.create(recursive: true);
              await file.writeAsBytes(data!.buffer.asUint8List());
              img.dispose();
            });
          }

          Future<void> hit(String label) async {
            final target = find.text(label);
            await t.ensureVisible(target);
            await t.pumpAndSettle();
            await t.tap(target);
            await t.pumpAndSettle();
          }

          expect(find.textContaining('Closed'), findsNothing);
          await hit('Airport · Accra · 14 High Street');
          expect(t.getSize(find.text('Airport')).height, lessThan(30 * scale));
          expect(find.byKey(const ValueKey('pump-plate')), findsOneWidget);
          await shot('entry');
          if (layout == 'pump_board') {
            await hit('1');
            await hit('2');
            await hit(scale == 1 ? 'Delete' : 'Del');
            await hit('3');
            expect(
              t.widget<Text>(find.byKey(const ValueKey('pump-plate'))).data,
              '13',
            );
            await shot('number');
            await hit('Continue with pump 13');
          } else {
            await t.enterText(find.byType(TextField).first, '13');
          }
          await hit('Diesel');
          await t.enterText(find.byType(TextField).last, '120.005');
          await t.pump();
          expect(find.textContaining('Enter a positive'), findsOneWidget);
          await t.enterText(find.byType(TextField).last, '120.05');
          await t.pumpAndSettle();
          await shot('amount');
          await hit('Review request');
          expect(find.text('NOT PAID'), findsOneWidget);
          expect(find.text('Pump 13'), findsOneWidget);
          expect(find.text('Diesel'), findsOneWidget);
          expect(find.text('GH₵ 120.05'), findsOneWidget);
          await shot('ticket');
          await hit('Edit request');
          await hit('Change station');
          await hit('Osu · Accra · 14 High Street');
          expect(find.text('120.05'), findsNothing);
          expect(find.text('13'), findsNothing);
          expect(find.text('NOT PAID'), findsNothing);
          expect(t.takeException(), isNull);
        },
      );
    }
  }
}
