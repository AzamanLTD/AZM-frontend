import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/utils/friendly_date_time.dart';

void main() {
  final now = DateTime(2026, 12, 16, 9);

  test('reads as weekday, day, month and a 12 hour clock', () {
    expect(
      friendlyDateTime(DateTime(2026, 12, 9, 16, 31, 44), now: now),
      'Wed 9 Dec, 4:31 PM',
    );
  });

  test('midnight and noon use 12, with the right meridiem', () {
    expect(
      friendlyDateTime(DateTime(2026, 12, 9, 0, 5), now: now),
      'Wed 9 Dec, 12:05 AM',
    );
    expect(
      friendlyDateTime(DateTime(2026, 12, 9, 12, 0), now: now),
      'Wed 9 Dec, 12:00 PM',
    );
  });

  test('another year is named, and the raw machine form never appears', () {
    final shown = friendlyDateTime(DateTime(2027, 1, 3, 8, 7), now: now);
    expect(shown, 'Sun 3 Jan 2027, 8:07 AM');
    expect(shown, isNot(contains('-')));
    expect(shown, isNot(contains(':07:')));
  });
}
