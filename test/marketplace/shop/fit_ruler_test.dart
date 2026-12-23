import 'package:azaman/marketplace/shop/fit_ruler.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Only intentional edits set the ruler and switching units keeps millimetres',
    (t) async {
      int? saved;
      Future<void> show(bool inches) async {
        await t.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: 300,
                child: FitRuler(
                  mm: saved,
                  origin: 760,
                  low: 300,
                  high: 2200,
                  inches: inches,
                  onChanged: (mm) => saved = mm,
                  ink: Colors.orange,
                ),
              ),
            ),
          ),
        );
      }

      await show(false);
      expect(saved, isNull);
      final ruler = find.byType(FitRuler);
      await t.tapAt(t.getCenter(ruler) + const Offset(50, 0));
      expect(saved, 800);
      await show(true);
      expect(saved, 800);
      await t.tapAt(t.getCenter(ruler) - const Offset(50, 0));
      expect(saved, 775);
      await show(false);
      await t.drag(ruler, const Offset(-3000, 0));
      expect(saved, 2200);
    },
  );
}
