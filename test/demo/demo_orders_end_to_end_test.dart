// The owner tests every process in the demo and expects it to finish with the
// seeded data. Eat and Shop orders were refused with "We could not confirm
// your order" because the demo signs in without a stored account id and the
// storefront service insists on one before it writes its durable record.
// These tests place the order the way the app does (the real services, the
// demo as the server, an empty secure storage) and require a confirmed state.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

Future<double> _balance() async {
  final res = await DemoServer.get('/auth/me/1');
  return (jsonDecode(res!.body)['user']['availableBalance'] as num).toDouble();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  setUp(() {
    // A cold demo start: nothing stored, so no account id is on the device.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
    SharedPreferences.setMockInitialValues({});
    AppConfig.enableDemoMode();
    DemoState.instance.reset();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
    AppConfig.clearDemoModeOverrideForTest();
  });

  Future<void> orderAndPay(String storeId, String productId) async {
    final service = StorefrontService();
    final before = await _balance();
    final result = await service.checkoutCart(
      businessProfileId: storeId,
      items: [
        {'productId': productId, 'quantity': 1},
      ],
      paymentMode: 'ESCROW',
      currency: 'GHS',
      operationType: 'storefront.checkout.test.$storeId',
      ref: FinancialOperationRef(),
    );
    final order = result['order'] as Map<String, dynamic>;
    expect(order['status'], 'AWAITING_PAYMENT');
    expect(await _balance(), before, reason: 'nothing is taken before pay');

    await service.fundEscrow(
      escrowId: order['escrow']['id'] as String,
      password: 'demo',
    );
    final detail = await service.getOrderDetail(order['id'] as String);
    expect((detail['order'] as Map)['status'], 'PAID');
    expect(await _balance(), lessThan(before));
  }

  test('an Eat order is placed and paid in the demo', () async {
    await orderAndPay('restaurant-001', 'dish-jollof');
  });

  test('a Shop order is placed and paid in the demo', () async {
    await orderAndPay('retail-002', 'any-product');
  });

  test('a Stay booking is confirmed in the demo', () async {
    final before = await _balance();
    final inDate = DateTime.now().add(const Duration(days: 10));
    final res = await HotelMarketplaceService().reserve(
      bizId: 'BIZ-HOTEL-001',
      roomId: 'room-hotel-001-101',
      checkIn: inDate,
      checkOut: inDate.add(const Duration(days: 2)),
      partySize: 2,
      operationType: 'hotel.reserve.test',
      ref: FinancialOperationRef(),
      payWithWallet: true,
      expectedTotalGhs: '2424.00',
    );
    expect((res['reservation'] ?? res)['escrow']['status'], 'FUNDED');
    expect(await _balance(), lessThan(before));
  });

  test('a Ride booking is paid and confirmed in the demo', () async {
    final before = await _balance();
    final seats = jsonDecode(
      (await DemoServer.get('/marketplace/transit/trips/trip-001/seats'))!.body,
    );
    final free = (seats['seats'] as List).firstWhere(
      (s) => s['status'] == 'AVAILABLE',
    );
    final quote = jsonDecode(
      (await DemoServer.get(
        '/marketplace/transit/trips/trip-001/quote?seats=${free['seatId']}',
      ))!.body,
    );
    final res = await MarketplaceBookingService().bookSeats(
      tripId: 'trip-001',
      seatIds: ['${free['seatId']}'],
      operationType: 'transit.book.test',
      ref: FinancialOperationRef(),
      payWithWallet: true,
      expectedTotalGhs: '${quote['totalGhs']}',
    );
    expect(res.paid, isTrue);
    expect(await _balance(), lessThan(before));
  });

  test('a Fuel payment returns a receipt in the demo', () async {
    final before = await _balance();
    final res = await ApiClient().post('/demo/fuel/pay', {
      'stationId': 'fuel-1',
      'pump': 3,
      'fuel': 'PETROL',
      'amountGhs': '100.00',
    });
    expect(jsonDecode(res.body)['receipt']['paidAt'], isNotNull);
    expect(await _balance(), lessThan(before));
  });
}
