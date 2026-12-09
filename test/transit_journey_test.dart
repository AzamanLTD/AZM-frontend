// My trips says where the coach is, as the crew tapped it on the
// conductor's phone: boarding, late and why, on the road with the arrival,
// arrived.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/screens/marketplace/my_transit_trips_screen.dart';
import 'package:azaman/services/marketplace_booking_service.dart';

class _FakeService extends MarketplaceBookingService {
  _FakeService(this.trips);
  final List<TransitBookingSummary> trips;
  @override
  Future<List<TransitBookingSummary>> myTransitBookings() async => trips;
}

RideJourney _j(Map<String, dynamic> m) => RideJourney.fromJson(m);

// Times are read as local; build them from local wall-clock values.
String _at(int h, int m) =>
    DateTime(2026, 12, 24, h, m).toUtc().toIso8601String();

void main() {
  test('each status reads as one line', () {
    expect(_j({'status': 'SCHEDULED'}).line, isNull);
    expect(_j({'status': 'BOARDING'}).line, 'Boarding now');
    expect(
      _j({
        'status': 'DELAYED',
        'departureAt': _at(6, 20),
        'delay': {'minutes': 20, 'reason': 'Tyre change'},
      }).line,
      'Running 20 min late: Tyre change · now leaves 06:20',
    );
    expect(
      _j({
        'status': 'DEPARTED',
        'departedAt': _at(6, 24),
        'arrivalAt': _at(10, 50),
        'delay': {'minutes': 20, 'reason': 'Tyre change', 'onRoad': false},
      }).line,
      'On the road since 06:24 · arrives about 10:50',
    );
    expect(
      _j({
        'status': 'DEPARTED',
        'departedAt': _at(6, 24),
        'arrivalAt': _at(10, 50),
        'delay': {
          'minutes': 30,
          'reason': 'Traffic',
          'onRoad': true,
          'expectedArrivalAt': _at(11, 20),
        },
      }).line,
      'On the road since 06:24 · Running 30 min late: Traffic · arrives about 11:20',
    );
    expect(
      _j({'status': 'ARRIVED', 'arrivedAt': _at(11, 5)}).line,
      'Arrived at 11:05',
    );
  });

  testWidgets('My trips shows the delay under the trip', (tester) async {
    const secure = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      secure,
      (call) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        secure,
        null,
      ),
    );
    SharedPreferences.setMockInitialValues({});
    final trip = TransitBookingSummary.fromJson({
      'id': 'b1',
      'bookingRef': 'TRN-1',
      'status': 'CONFIRMED',
      'pickupAddress': 'Accra',
      'dropoffAddress': 'Kumasi',
      'scheduledAt': _at(6, 20),
      'amountUsdc': 0,
      'journey': {
        'status': 'DELAYED',
        'departureAt': _at(6, 20),
        'delay': {'minutes': 20, 'reason': 'Tyre change'},
      },
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          marketplaceBookingServiceProvider.overrideWithValue(
            _FakeService([trip]),
          ),
        ],
        child: const MaterialApp(home: MyTransitTripsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.text('Running 20 min late: Tyre change · now leaves 06:20'),
      findsOneWidget,
    );
  });
}
