import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/handlers/ride_handlers.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/experiences/transit/ride_vehicle.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the preview resolves a departure by id with its fare and operator', () {
    final id = demoTrips().first.id;
    final result = rideHandler(
      DemoCall(method: 'GET', endpoint: '/marketplace/transit/trips/$id'),
    );
    final json = (result!.body as Map)['trip'] as Map<String, dynamic>;
    final trip = TransitTrip.fromJson(json);
    expect(trip.id, id);
    expect(trip.operatorName, isNotEmpty);
    expect(trip.fareGhs, json['fare']['fromGhs']);
    expect(trip.vehicleMake, json['vehicle']['make']);
  });
  test('a photo takes priority and old responses keep their public name', () {
    final trip = TransitTrip.fromJson({
      'businessProfile': {'businessName': 'Coaches'},
      'vehicle': {
        'imageUrl': 'https://example.org/coach.jpg',
        'color': 'White',
        'generic': false,
      },
    });
    expect(trip.operatorName, 'Coaches');
    expect(trip.vehicleColor, 'White');
    expect(trip.vehicleImageUrl, 'https://example.org/coach.jpg');
    expect(RideDeparture.parseOperatorAccent('White'), isNull);
  });
  testWidgets('the generic coach shows the short name and brand colour', (
    tester,
  ) async {
    final trip = TransitTrip.fromJson({
      'operator': {
        'name': 'Coaches',
        'liveryName': 'Express',
        'accentColor': '#345678',
      },
      'vehicle': {'type': 'COACH', 'generic': true},
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: RideVehicle(
                name: trip.operatorName,
                shortName: trip.operatorLiveryName,
                type: trip.vehicleType,
                accent: RideDeparture.parseOperatorAccent(
                  trip.operatorAccentHex,
                ),
                ink: Colors.black,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Express'), findsOneWidget);
    expect(
      tester.widget<AzVehicleImage>(find.byType(AzVehicleImage)).livery,
      const Color(0xff345678),
    );
  });
}
