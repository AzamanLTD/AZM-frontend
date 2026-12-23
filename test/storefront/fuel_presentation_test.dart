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
  const templates = ['station', 'services', 'finder'];

  Future<void> pumpStyled(
    WidgetTester tester,
    String template, {
    String? price,
    String heading = 'clean',
    String label = 'plain',
    double width = 390,
    double scale = 1,
    List<String>? calls,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: kGoldenFontFamily),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: FuelPresentation(
              presentation: StorePresentation.fromExperience({
                if (price != null)
                  'styling': {
                    'version': 1,
                    'price': price,
                    'heading': heading,
                    'label': label,
                    'photo': 'original',
                  },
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
              }, 'FUEL')!,
              brand: Colors.green,
              stations: [
                station('Accra', 'Osu'),
                station('Accra', 'Labone'),
                station('Kumasi', 'Adum'),
              ],
              products: const [],
              launch: (calls ?? []).add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (template == 'services') {
      expect(find.byKey(const ValueKey('station-Osu')), findsOneWidget);
      await tester.tap(find.text('All stations'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('station-Osu')), findsNothing);
      await tester.tap(find.text('All stations'));
      await tester.pumpAndSettle();
    }
  }

  Finder inOsu(String text) => find.descendant(
    of: find.byKey(const ValueKey('station-Osu')),
    matching: find.text(text),
  );

  for (final template in templates) {
    testWidgets('Fuel $template styles the hours, never a price', (
      tester,
    ) async {
      const whole = 'Usual hours today: 06:00 to 22:00';
      const address = '14 High Street, Accra';
      await pumpStyled(tester, template);
      expect(
        tester.getTopLeft(inOsu(whole)).dy,
        lessThan(tester.getTopLeft(inOsu(address)).dy),
      );

      await pumpStyled(tester, template, price: 'below');
      expect(
        tester.getTopLeft(inOsu(whole)).dy,
        greaterThan(tester.getTopLeft(inOsu(address)).dy),
      );

      final calls = <String>[];
      await pumpStyled(
        tester,
        template,
        price: 'aligned',
        width: 900,
        calls: calls,
      );
      // The figure and what it is stay together, across from the name.
      final hours = tester.getRect(inOsu('06:00 to 22:00'));
      final words = tester.getRect(inOsu('Usual hours today'));
      final name = tester.getRect(inOsu('Osu'));
      expect(hours.left, words.left);
      expect(hours.top, closeTo(words.bottom, 0.01));
      expect(words.left, greaterThan(name.right));
      expect(words.top, name.top);
      expect(find.textContaining('GH₵'), findsNothing);
      await tester.tap(inOsu('Call station'));
      expect(calls, ['tel:+233200000000']);
    });

    testWidgets('Fuel $template styled fits a 320 phone at double text', (
      tester,
    ) async {
      for (final (price, label) in [
        ('aligned', 'numbered'),
        ('below', 'category'),
      ]) {
        await pumpStyled(
          tester,
          template,
          price: price,
          label: label,
          heading: 'bold',
          width: 320,
          scale: 2,
        );
        expect(tester.takeException(), isNull, reason: '$price $label');
        expect(inOsu(label == 'numbered' ? '01' : 'Accra'), findsOneWidget);
      }
    });

    testWidgets(
      'Fuel $template styled capture',
      skip: !const bool.fromEnvironment('STORE_CAPTURE'),
      (tester) async {
        await tester.runAsync(() async {
          await loadGoldenFonts();
          final serif = File('C:/Windows/Fonts/georgia.ttf');
          final font =
              await (serif.existsSync() ? serif : File(kGoldenFontPath))
                  .readAsBytes();
          await (FontLoader(
            'Georgia',
          )..addFont(Future.value(ByteData.sublistView(font)))).load();
          final bytes = await File(
            'test/goldens/fonts/hugeicons-stroke.ttf',
          ).readAsBytes();
          await (FontLoader(
            'packages/hugeicons_pro/HugeIconsStroke',
          )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
        });
        await pumpStyled(
          tester,
          template,
          price: template == 'finder' ? 'below' : 'aligned',
          heading: template == 'station' ? 'editorial' : 'clean',
          label: template == 'station' ? 'category' : 'numbered',
        );
        // Use a phone viewport for evidence, keeping the taller test surface
        // for interaction checks that need to reach every station.
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find
              .ancestor(
                of: find.byType(FuelPresentation),
                matching: find.byType(RepaintBoundary),
              )
              .first,
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('.screenshots/templates/fuel-$template-styled.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      },
    );
  }

  testWidgets('Fuel numbers a station the same wherever it is listed', (
    tester,
  ) async {
    await pumpStyled(
      tester,
      'station',
      price: 'aligned',
      heading: 'editorial',
      label: 'numbered',
    );
    expect(
      tester.widget<Text>(find.text('Westway')).style!.fontFamily,
      'Georgia',
    );
    expect(inOsu('01'), findsOneWidget);
    expect(find.text('02'), findsOneWidget);
    await tester.tap(find.text('Next station'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('station-Labone')),
        matching: find.text('02'),
      ),
      findsOneWidget,
    );
    expect(find.text('01'), findsOneWidget);
  });

  for (final template in templates) {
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
                            'id': 'sold',
                            'businessProfileId': 'west',
                            'locationId': 'Osu',
                            'name': 'Sold out service',
                            'soldOut': true,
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
          expect(find.text('Sold out service'), findsNothing);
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
          expect(find.text('Osu'), findsOneWidget);
          await tester.tap(find.text('Car wash'));
          await tester.pumpAndSettle();
          expect(find.text('Osu'), findsNothing);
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
