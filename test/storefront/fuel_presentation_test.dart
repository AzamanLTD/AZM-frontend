import 'dart:io';
import 'package:flutter/services.dart';
import '../goldens/golden_harness.dart';
import 'dart:ui' as ui;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/storefront/widgets/fuel_presentation.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

StationDetails station(String city, String name, {bool active = true}) =>
    StationDetails(
      BusinessLocation(
        id: name,
        businessProfileId: 'west',
        label: name,
        address: '14 High Street',
        city: city,
        phoneNumber: '+233 20 000 0000',
        galleryUrls: const [],
        isPrimary: false,
        isActive: active,
        operatingHours: {for (final d in kStationDays) d: '06:00-22:00'},
        latitude: 5.6,
        longitude: -0.1,
      ),
      null,
    );
void main() {
  for (final template in ['station', 'services', 'finder']) {
    testWidgets(
      'Fuel $template uses active public branches and works at large text',
      (tester) async {
        if (const bool.fromEnvironment('STORE_CAPTURE')) {
          await tester.runAsync(() async {
            await loadGoldenFonts();
            final bytes = await File(
              'test/goldens/fonts/hugeicons-stroke.ttf',
            ).readAsBytes();
            await (FontLoader(
              'packages/hugeicons_pro/HugeIconsStroke',
            )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
          });
        }
        final boundary = GlobalKey();
        final calls = <String>[];
        final design = StorePresentation.fromExperience({
          'presentation': {
            'version': 1,
            'template': template,
            'palette': 'forest',
            'heading': 'Westway',
            'media': 'square',
            'density': 'airy',
            'showDescription': true,
            'selection': [],
          },
        }, 'FUEL')!;
        Future<void> mount(double scale) async {
          await tester.binding.setSurfaceSize(const Size(320, 760));
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(fontFamily: kGoldenFontFamily),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: RepaintBoundary(
                  key: boundary,
                  child: Scaffold(
                    body: SingleChildScrollView(
                      child: FuelPresentation(
                        presentation: design,
                        brand: Colors.green,
                        stations: [
                          station('Accra', 'Osu'),
                          station('Kumasi', 'Adum'),
                          station('Accra', 'Closed branch', active: false),
                        ],
                        products: [
                          BusinessProduct.fromJson({
                            'id': 'item',
                            'businessProfileId': 'west',
                            'locationId': 'Osu',
                            'name': 'Car wash',
                          }),
                          BusinessProduct.fromJson({
                            'id': 'other',
                            'businessProfileId': 'west',
                            'locationId': 'another',
                            'name': 'Wrong branch',
                          }),
                        ],
                        launch: calls.add,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Closed branch'), findsNothing);
          expect(find.text('Wrong branch'), findsNothing);
        }

        addTearDown(() => tester.binding.setSurfaceSize(null));
        await mount(1);
        if (const bool.fromEnvironment('STORE_CAPTURE')) {
          await tester.runAsync(() async {
            final img =
                await (boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
            final file = File('.screenshots/templates/fuel-$template.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            img.dispose();
          });
        }
        await mount(2);
        if (template == 'finder') {
          expect(find.text('Adum'), findsNothing);
          await tester.tap(find.text('Kumasi'));
          await tester.pumpAndSettle();
          expect(find.text('Osu'), findsNothing);
        } else if (template == 'services') {
          await tester.tap(find.text('Car wash'));
          await tester.pumpAndSettle();
          expect(find.text('Osu'), findsOneWidget);
          expect(find.text('Adum'), findsNothing);
        } else {
          await tester.ensureVisible(find.text('Next station'));
          await tester.tap(find.text('Next station'));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('station-Adum')), findsOneWidget);
        }
        await tester.ensureVisible(find.text('Call station').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Call station').last);
        expect(calls, ['tel:+233200000000']);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
