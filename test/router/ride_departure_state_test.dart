import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Departure extends Fake implements GoRouterState {
  _Departure(this.trip);
  final String trip;
  @override
  Map<String, String> get pathParameters => {'tripId': trip};
}

void main() {
  testWidgets(
    'Replacing a departure cannot reuse selected seats or passengers',
    (tester) async {
      final router = createAppRouter();
      addTearDown(router.dispose);
      final route = router.configuration.routes
          .whereType<GoRoute>()
          .singleWhere((r) => r.path == '/marketplace/transit/:tripId/seats');
      await tester.pumpWidget(const SizedBox.shrink());
      final context = tester.element(find.byType(SizedBox));
      Widget screen(String id) => route.builder!(context, _Departure(id));
      final coach = screen('coach');
      final van = screen('van');
      expect(coach, isA<TransitSeatSelectionScreen>());
      expect((van as TransitSeatSelectionScreen).tripId, 'van');
      expect(Widget.canUpdate(coach, screen('coach')), isTrue);
      expect(Widget.canUpdate(coach, van), isFalse);
    },
  );
}
