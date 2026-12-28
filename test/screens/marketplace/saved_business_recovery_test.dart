import 'dart:async';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/saved_businesses_provider.dart';
import 'package:azaman/screens/marketplace/saved_businesses_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Stores extends Fake implements BusinessService {
  final calls = <String>[];
  final slow = Completer<BusinessProfile?>();
  @override
  Future<BusinessProfile?> getBusinessByBizId(String id) async {
    calls.add(id);
    if (id == 'BIZ-A') return slow.future;
    if (calls.where((entry) => entry == id).length == 1) {
      throw Exception('offline');
    }
    return BusinessProfile.fromJson({
      'id': 'b',
      'bizId': id,
      'businessName': 'Palm House',
      'category': 'HOSPITALITY',
    });
  }
}

void main() {
  testWidgets(
    'late bookmarks load independently and retry only the failed store',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final stores = _Stores();
      final bookmarks = SavedBusinessesNotifier(ownerId: 'reader');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            savedBusinessesProvider.overrideWith((ref) => bookmarks),
            businessServiceProvider.overrideWithValue(stores),
            savedProductsProvider.overrideWith((ref) async => []),
          ],
          child: const MaterialApp(home: SavedBusinessesScreen()),
        ),
      );
      await tester.pump();
      expect(find.text('No saved businesses'), findsOneWidget);
      await bookmarks.toggle('BIZ-A');
      await bookmarks.toggle('BIZ-B');
      await tester.pump();
      await tester.pump();
      expect(stores.calls, ['BIZ-A', 'BIZ-B']);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Palm House'), findsOneWidget);
      expect(stores.calls, ['BIZ-A', 'BIZ-B', 'BIZ-B']);
      await bookmarks.remove('BIZ-A');
      await tester.pump();
      stores.slow.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('Business unavailable'), findsNothing);
      expect(find.text('Palm House'), findsOneWidget);
    },
  );
}
