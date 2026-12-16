// What stage an order is in is read from the store's own words, never guessed:
// an unrecognised word leaves the stage unknown, and delivered counts only when
// the store said so or an arrival was recorded.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/orders/order_progress.dart';

void main() {
  test('store words map to the four stages', () {
    expect(stageOfStatus('confirmed'), TrackStage.confirmed);
    expect(stageOfStatus('PREPARING'), TrackStage.preparing);
    expect(stageOfStatus('out_for_delivery'), TrackStage.onTheWay);
    expect(stageOfStatus('delivered'), TrackStage.delivered);
  });

  test('an unrecognised word is unknown, not progress', () {
    expect(stageOfStatus('pending review'), isNull);
    expect(currentStage(['mystery']), isNull);
    expect(currentStage(const []), isNull);
  });

  test('the furthest recognised stage wins, in any order', () {
    expect(
      currentStage(['preparing', 'confirmed', 'out_for_delivery', 'x']),
      TrackStage.onTheWay,
    );
  });

  test('a recorded arrival means delivered', () {
    expect(currentStage(['preparing'], arrived: true), TrackStage.delivered);
  });

  test('steps: nothing is done or current while the stage is unknown', () {
    final unknown = stageSteps(null);
    expect(unknown.any((s) => s.done || s.current), isFalse);
    final onWay = stageSteps(TrackStage.onTheWay);
    expect(onWay.where((s) => s.done).length, 2);
    expect(onWay[2].current, isTrue);
  });

  test('the countdown is a dash-free phrase or null', () {
    final now = DateTime(2026, 12, 15, 12);
    expect(etaCountdown(null, now: now), isNull);
    expect(etaCountdown(now.add(const Duration(minutes: 12)), now: now), '12 min');
    expect(
      etaCountdown(now.add(const Duration(minutes: 65)), now: now),
      '1 h 05 min',
    );
    expect(etaCountdown(now.subtract(const Duration(minutes: 1)), now: now), 'Arrived');
  });
}
