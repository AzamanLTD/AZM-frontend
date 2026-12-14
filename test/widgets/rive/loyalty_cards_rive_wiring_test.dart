import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/loyalty_cards_screen.dart';

void main() {
  testWidgets(
    'loyalty loading state keeps its spinner as the loader fallback',
    (t) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [loyaltyCardsProvider.overrideWith((ref) => _Never())],
          child: const MaterialApp(home: LoyaltyCardsScreen()),
        ),
      );
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}

class _Never extends LoyaltyCardsNotifier {
  @override
  Future<void> load() async {}
}
