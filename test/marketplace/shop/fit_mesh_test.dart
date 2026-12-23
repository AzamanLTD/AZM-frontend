import 'dart:math' as math;
import 'package:azaman/marketplace/shop/fit_mesh.dart';
import 'package:flutter_test/flutter_test.dart';

double length(Ring r) {
  double sum = 0;
  for (int i = 0; i < r.length; i++) {
    final a = r[i], b = r[(i + 1) % r.length];
    sum += math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$3 - b.$3, 2));
  }
  return sum;
}

void main() {
  test('Drawing limits never change an entered value for matching', () {
    final record = {'Waist': 2020};
    expect(fitsDrawing('Waist', 2020), isFalse);
    expect(fitsDrawing('Waist', 2000), isTrue);
    expect(fitIllustration(record, 0)['Waist'], 2020);
    expect(length(fitMesh(record, 0)['Trunk']![18]), closeTo(200, .01));
    expect(record['Waist'], 2020);
  });

  test(
    'Changing one size moves neighbouring areas without filling the profile',
    () {
      final entry = {'Hips': 1200};
      final view = fitIllustration(entry, 0);
      expect(view['Thigh'], greaterThan(fitExample('Thigh', 0)));
      expect(view['Waist'], greaterThan(fitExample('Waist', 0)));
      expect(
        view['Bust or chest'],
        greaterThan(fitExample('Bust or chest', 0)),
      );
      expect(view.containsKey('Left foot'), isFalse);
      expect(entry, {'Hips': 1200});
      final arm = fitMesh({'Upper arm': 410}, 0);
      final original = fitMesh({}, 0);
      expect(
        length(arm['Left arm']![16]),
        greaterThan(length(original['Left arm']![16])),
      );
      expect(
        length(fitMesh(entry, 0)['Left leg']![18]),
        greaterThan(length(original['Left leg']![18])),
      );
    },
  );
  test('Entered tape lines remain fixed across edit order and a hip sweep', () {
    for (int hips = 920; hips <= 1300; hips += 20) {
      final values = {
        'Waist': 760,
        'Hips': hips,
        'Thigh': 620,
        'Upper arm': 315,
      };
      final reverse = Map.fromEntries(values.entries.toList().reversed);
      expect(fitIllustration(values, 2), fitIllustration(reverse, 2));
      final m = fitMesh(values, 2, seatProfile: .7);
      expect(length(m['Trunk']![18]), closeTo(76, .001));
      expect(length(m['Trunk']!.last), closeTo(hips / 10, .001));
      expect(length(m['Right leg']![6]), closeTo(62, .001));
      expect(length(m['Left arm']![10]), closeTo(31.5, .001));
      expect(
        m.values
            .expand((p) => p)
            .expand((r) => r)
            .every((p) => p.$1.isFinite && p.$2.isFinite && p.$3.isFinite),
        isTrue,
      );
    }
  });

  for (final (i, name) in fitShapes.indexed) {
    test('$name seat projection changes depth while preserving tape lines', () {
      final values = {'Waist': 800, 'Hips': 1080, 'Thigh': 620};
      double previous = double.infinity;
      for (final v in [-1.0, -.5, 0.0, .5, 1.0]) {
        final model = fitMesh(values, i, seatProfile: v);
        final ring = model['Trunk']!.last;
        final back = ring.map((p) => p.$3).reduce(math.min);
        expect(back, lessThan(previous));
        previous = back;
        expect(length(ring), closeTo(108, .001));
        expect(length(model['Trunk']![18]), closeTo(80, .001));
        expect(length(model['Left leg']![6]), closeTo(62, .001));
        expect(model['Left leg']![0][5], ring[8]);
      }
    });
    test(
      '$name hips and thighs share a continuous boundary down to the inseam',
      () {
        for (final thigh in [480, 610, 760]) {
          final m = fitMesh({'Thigh': thigh}, i);
          final left = m['Left leg']!,
              right = m['Right leg']!,
              hip = m['Trunk']!.last;
          for (final sign in [-1, 1]) {
            final leg = sign > 0 ? left : right;
            for (int j = 0; j <= 16; j++) {
              final a = hip[(sign * j) % 32],
                  b = leg.first[(sign * (j - 3)) % 20];
              expect(a.$1, closeTo(b.$1, 1e-8));
              expect(a.$2, b.$2);
              expect(a.$3, b.$3);
            }
            expect(length(leg[6]) * 10, closeTo(thigh, .01));
            expect(leg[6].every((p) => p.$1 * sign > 0), isTrue);
          }
          for (int row = 0; row <= 5; row++) {
            for (int j = 13; j <= 17; j++) {
              expect(left[row][j], right[row][(-j) % 20]);
            }
          }
          expect(left[5].first.$2, 90);
        }
      },
    );
    test(
      'The $name ruler starts on the illustrated dimensions without filling the profile',
      () {
        final profile = <String, int>{};
        final mesh = fitMesh(profile, i);
        for (final (point, level) in [
          ('Bust or chest', 10),
          ('Waist', 18),
          ('Hips', 26),
        ]) {
          expect(
            length(mesh['Trunk']![level]) * 10,
            closeTo(fitExample(point, i), .01),
          );
        }
        expect(profile, isEmpty);
      },
    );
    test(
      '$name respects measured tape lines and keeps unset points private',
      () {
        final values = Map.unmodifiable(<String, int>{
          'Bust or chest': 986,
          'Waist': 812,
          'Hips': 1123,
          'Thigh': 634,
          'Upper arm': 319,
          'Inside leg': 810,
          'Arm length': 610,
        }).cast<String, int>();
        final mesh = fitMesh(values, i);
        expect(length(mesh['Trunk']![10]), closeTo(98.6, .01));
        expect(length(mesh['Trunk']![18]), closeTo(81.2, .01));
        expect(length(mesh['Trunk']![26]), closeTo(112.3, .01));
        expect(length(mesh['Left arm']![10]), closeTo(31.9, .01));
        expect(length(mesh['Right leg']![6]), closeTo(63.4, .01));
        expect(mesh['Left leg']![24].first.$2 - 90, 81);
        expect(values.containsKey('Shoulder breadth'), false);
      },
    );
  }
  test('Feet change independently and use the entered width', () {
    final m = fitMesh(
      {'Left foot': 252, 'Right foot': 263, 'Foot width': 101},
      0,
      feet: true,
    );
    for (final (side, target) in [('Left', 25.2), ('Right', 26.3)]) {
      final foot = m['$side foot']!;
      expect(
        m['$side toe 0']!.last.first.$3 - foot.first.first.$3,
        closeTo(target, .001),
      );
      expect(foot[10][5].$1 - foot[10][15].$1, closeTo(10.1, .001));
    }
  });
}
