// THE TRACKING PAGE KEEPS ASKING THE SERVER WHILE THE ORDER IS OPEN.
//
// With no socket event (the demo has none) the stage and courier would freeze
// on the first answer. The page refetches on a timer and stops once the
// server says the order is delivered.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/orders/order_tracking_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('refetches on the timer while the order is not delivered', (
    tester,
  ) async {
    var tracking = 0, timeline = 0;
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderTrackingProvider.overrideWith((ref, id) async {
            tracking++;
            return null;
          }),
          orderTimelineProvider.overrideWith((ref, id) async {
            timeline++;
            return const <TimelineEvent>[];
          }),
        ],
        child: const MaterialApp(home: OrderTrackingScreen(orderId: 'o1')),
      ),
    );
    await tester.pump();
    final before = (tracking, timeline);
    await tester.pump(kOrderTrackingPoll);
    await tester.pump();
    expect(tracking, greaterThan(before.$1));
    expect(timeline, greaterThan(before.$2));
  });
}
