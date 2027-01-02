import 'package:azaman/marketplace/experiences/hotel/stay_decision.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_explorer.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final open in [true, false]) {
    testWidgets('Guide hands off only a quoted room, availability $open', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await t.binding.setSurfaceSize(const Size(360, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final from = DateUtils.dateOnly(
        DateTime.now(),
      ).add(const Duration(days: 5));
      final decision = stayDecisionProvider('BIZ-TEST');
      final listed = [
        for (final id in ['12', '11', '13'])
          HotelRoom(
            id: id,
            businessProfileId: 'a',
            roomNumber: id,
            roomType: 'DELUXE',
            capacity: 2,
            status: 'AVAILABLE',
            basePriceUsdc: 0,
            priceGhs: '120',
            amenities: ['Wi-Fi', if (id == '12') 'Balcony'],
            imageUrls: const [],
          ),
      ];
      var reviews = 0;
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            decision.overrideWith(
              (ref) => StayDecision(
                checkIn: from,
                checkOut: from.add(const Duration(days: 2)),
              ),
            ),
            stayQuoteProvider.overrideWith(
              (ref, key) async => StayQuote(
                guests: 1,
                nights: 2,
                rooms: {
                  for (final id in ['11', '12'])
                    id: RoomQuote(
                      roomId: id,
                      bookable: open,
                      totalUsdc: 0,
                      totalGhs: id == '11' ? '220.12' : '290.12',
                    ),
                },
              ),
            ),
          ],
          child: MaterialApp(
            home: StayGuide(
              business: BusinessProfile.fromJson({
                'id': 'a',
                'bizId': 'BIZ-TEST',
                'businessName': 'Test hotel',
                'category': 'HOSPITALITY',
              }),
              rooms: listed,
              photos: const [],
              onInfo: () {},
              onReview: () {
                reviews++;
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      if (open) {
        expect(find.textContaining('220.12'), findsOneWidget);
        expect(find.text('2 matching rooms'), findsOneWidget);
      } else {
        expect(find.textContaining('220.12'), findsNothing);
      }
      await tap(find.text('Choose room needs'));
      expect(find.bySemanticsLabel('Stay dates selected'), findsOneWidget);
      if (!open) {
        expect(find.text('See rooms'), findsNothing);
        expect(find.text('Review stay'), findsNothing);
        expect(find.text('Change stay'), findsOneWidget);
        return;
      }
      expect(find.text('2 matching rooms'), findsOneWidget);
      final first = find.byKey(const ValueKey('inspect-room-11'));
      final balcony = find.byKey(const ValueKey('inspect-room-12'));
      expect(t.getTopLeft(first).dy, lessThan(t.getTopLeft(balcony).dy));
      expect(find.byKey(const ValueKey('inspect-room-13')), findsNothing);
      expect(
        find
            .textContaining('220.12')
            .evaluate()
            .any((e) => (e.widget as Text).data!.contains('290.12')),
        isTrue,
      );
      expect(
        find.descendant(of: balcony, matching: find.textContaining('Balcony')),
        findsOneWidget,
      );
      await tap(balcony);
      expect(find.textContaining('290.12'), findsOneWidget);
      expect(reviews, 0);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(find.text('See rooms'));
      expect(find.textContaining('220.12'), findsOneWidget);
      await tap(find.textContaining('more').last);
      expect(find.textContaining('290.12'), findsOneWidget);
      await tap(find.text('Review stay'));
      expect(reviews, 1);
      expect(
        ProviderScope.containerOf(
          t.element(find.byType(StayGuide)),
          listen: false,
        ).read(decision).roomId,
        '12',
      );
    });
  }
}
