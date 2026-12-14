// Visual record: Your trips and the boarding pass, light and dark, with real
// fonts (FontLoader pattern; test/goldens/README.md).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/my_transit_trips_screen.dart';
import 'package:azaman/screens/marketplace/transit_boarding_qr_screen.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_sheet.dart';

bool _fontsLoaded = false;
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  for (final (family, path) in [
    ('Inter', 'assets/fonts/Inter-Variable.ttf'),
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
  _fontsLoaded = true;
}

final _trips = [
  TransitBookingSummary(
    id: 'a',
    bookingRef: 'TRN-4F2A',
    status: 'CONFIRMED',
    origin: 'Circle',
    destination: 'Madina',
    amountUsdc: 0,
    departureAt: DateTime(2026, 12, 1, 7, 30),
    operatorName: 'Madina Line',
    payment: 'HELD',
    currency: 'GHS',
    amountGhs: '12.00',
    feeGhs: '0.60',
    vehicleType: 'MPV',
    vehicleMake: 'Toyota',
    vehicleModel: 'Voxy',
    licensePlate: 'GR 4821-24',
    driverName: 'Kwame',
    journey: RideJourney(
      status: 'DELAYED',
      departureAt: DateTime(2026, 12, 1, 7, 50),
      delayMinutes: 20,
      delayReason: 'Waiting for the last passengers',
    ),
  ),
  TransitBookingSummary(
    id: 'b',
    bookingRef: 'TRN-91C0',
    status: 'COMPLETED',
    origin: 'Accra',
    destination: 'Kumasi',
    amountUsdc: 0,
    departureAt: DateTime(2026, 11, 20, 6, 0),
    operatorName: 'VIP Jeoun',
    payment: 'PAID_OUT',
    currency: 'GHS',
    amountGhs: '180.00',
    feeGhs: '9.00',
    vehicleType: 'COACH',
    vehicleMake: 'Yutong',
    vehicleModel: 'Coach',
    journey: RideJourney(
      status: 'ARRIVED',
      arrivedAt: DateTime(2026, 11, 20, 10, 40),
    ),
  ),
];

class _StillTier extends AzTierController {
  @override
  AzTierState build() =>
      const AzTierState(override: AzTierOverride.still, loaded: true);
}

class _Fake extends MarketplaceBookingService {
  @override
  Future<List<TransitBookingSummary>> myTransitBookings() async => _trips;

  @override
  Future<TransitBoardingCode> transitBoardingCode(
    String bookingId,
  ) async => TransitBoardingCode(
    qrPayload:
        '{"token":"eyJ0eXAiOiJUUkFOU0lUX0NIRUNLSU4iLCJiaWQiOiJhIn0.${'c' * 64}","type":"AZAMAN_TRANSIT_CHECKIN"}',
    expiresAt: DateTime(2026, 12, 1, 7, 20),
  );
}

void main() {
  for (final screen in ['trips', 'pass', 'ticket']) {
    for (final dark in [false, true]) {
      final name = '${screen}_${dark ? 'dark' : 'light'}';
      testWidgets('transit $name capture', (tester) async {
        SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
        final tp = ThemeProvider();
        tester.view
          ..physicalSize = const Size(360, 780) * 3.0
          ..devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);
        await tester.runAsync(_loadFonts);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeProvider.overrideWith((ref) => tp),
              azTierControllerProvider.overrideWith(_StillTier.new),
              marketplaceBookingServiceProvider.overrideWithValue(_Fake()),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeProvider.getThemeData(
                dark ? AzamanTheme.dark : AzamanTheme.light,
              ),
              home: RepaintBoundary(
                child: switch (screen) {
                  'trips' => const MyTransitTripsScreen(),
                  'ticket' => Scaffold(
                    backgroundColor: tp.colors.background,
                    body: Align(
                      alignment: Alignment.bottomCenter,
                      child: RideTicketSheet(
                        trip: _trips.first,
                        colors: tp.colors,
                        onBoardingQr: () {},
                      ),
                    ),
                  ),
                  _ => const TransitBoardingQrScreen(bookingId: 'a'),
                },
              ),
            ),
          ),
        );
        await tester.pump();
        // Let the vehicle pictures decode before the capture.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await expectLater(
          find.byType(RepaintBoundary).first,
          matchesGoldenFile('../../goldens/transit/$name.png'),
        );
      });
    }
  }
}
