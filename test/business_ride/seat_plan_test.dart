import 'package:azaman/business_ride/seat_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const stamp = '2026-12-28T18:00:00.000Z';
  const seat = {
    'row': 1,
    'col': 1,
    'type': 'WINDOW',
    'seatId': 'Front',
    'tier': 'VIP',
    'status': 'AVAILABLE',
  };
  SeatPlan? read(List<Object?> cells) => SeatPlan.parse({
    'rows': 1,
    'cols': 2,
    'layout': cells,
    'updatedAt': stamp,
  });

  test(
    'every supported initial capacity fits and extra places start empty',
    () {
      for (var seats = 1; seats <= 400; seats++) {
        final draft = SeatPlan.start(seats)!;
        expect(draft.layout.length, lessThanOrEqualTo(400));
        expect(draft.count, seats);
        expect(
          draft.layout.map((v) => v['seatId']).toSet().length,
          draft.rows * draft.cols,
        );
        expect(draft.request, containsPair('expectedUpdatedAt', null));
      }
      expect(SeatPlan.start(null), isNull);
      expect(SeatPlan.start(401), isNull);
    },
  );

  test(
    'resize and cycle never renumber a paid passenger or strip its tier',
    () {
      final plan = read([seat])!;
      final expanded = plan.resize(2, 3)!;
      expect(expanded.count, 1);
      expect(expanded.at(1, 2)['type'], 'NONE');
      expect(expanded.cycle(1, 1).at(1, 1), {...seat, 'type': 'AISLE'});
      expect(expanded.resize(1, 1)!.resize(2, 3)!.at(1, 1), seat);
      expect(expanded.request['expectedUpdatedAt'], stamp);
      expect(plan.resize(40, 12), isNull);
    },
  );

  test('blocked seats cannot be changed by tapping or trimming a column', () {
    final plan = read([
      seat,
      {...seat, 'seatId': 'Back', 'col': 2, 'status': 'BLOCKED'},
    ])!;
    expect(plan.count, 1);
    expect(plan.cycle(1, 2), same(plan));
    expect(plan.resize(1, 1), isNull);
  });

  test('legacy voids stay empty and ambiguous grids cannot be overwritten', () {
    expect(
      read([
        {...seat, 'type': 'EMPTY'},
      ])!.count,
      0,
    );
    expect(read([seat, seat]), isNull);
    expect(
      read([
        seat,
        {...seat, 'col': 2},
      ]),
      isNull,
    );
    expect(
      read([
        {...seat, 'seatId': '1B'},
      ]),
      isNull,
    );
    expect(
      read([
        {...seat, 'row': 2},
      ]),
      isNull,
    );
    expect(
      SeatPlan.parse({
        'layout': [seat],
        'rows': 1,
        'cols': 1,
      }),
      isNull,
    );
  });
}
