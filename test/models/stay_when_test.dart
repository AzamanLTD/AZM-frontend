// A stay is said the same way everywhere, and never moves to another date.

import 'package:azaman/models/stay_when.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nights are counted between the days', () {
    final w = StayWhen.read({
      'startDatetime': '2031-01-12T14:00:00.000Z',
      'endDatetime': '2031-01-14T11:00:00.000Z',
    })!;
    expect(w.words, '12 Jan to 14 Jan · 2 nights');
    expect(w.forDay, isFalse);
    expect(w.length, '2 nights');
    expect((w.firstSent, w.lastSent), ('2031-01-12', '2031-01-14'));
  });

  test('a room for the day has hours and no nights', () {
    final w = StayWhen.read({
      'kind': 'DAY',
      'from': '09:00',
      'until': '17:00',
      'startDatetime': '2031-01-12T09:00:00.000Z',
      'endDatetime': '2031-01-12T17:00:00.000Z',
    })!;
    expect(w.words, '12 Jan, 09:00 to 17:00');
    expect(w.nights, isNull);
    expect(w.length, 'For the day');
  });

  test('the hours come from the moments when they are not named', () {
    final w = StayWhen.read({
      'kind': 'DAY',
      'startDatetime': '2031-01-12T08:30:00.000Z',
      'endDatetime': '2031-01-12T18:00:00.000Z',
    })!;
    expect(w.words, '12 Jan, 08:30 to 18:00');
  });

  test('a table or an appointment is a moment', () {
    final w = StayWhen.read({
      'startDatetime': '2031-01-12T19:00:00.000Z',
    }, room: false)!;
    expect(w.words, '12 Jan at 19:00');
    expect(w.forDay, isFalse);
  });

  test('what cannot be read is not guessed', () {
    expect(StayWhen.read({}), isNull);
    expect(StayWhen.read({'startDatetime': '2031-01-12'}), isNull);
    expect(OtherDates.read(null), isNull);
  });

  test('until when an answer is due', () {
    final now = DateTime.utc(2031, 1, 11, 12);
    String? at(DateTime t) => answerWords(t, now: now);
    expect(answerWords(null), isNull);
    expect(at(DateTime.utc(2031, 1, 11, 12, 12)), 'Answer within 12 minutes');
    expect(at(DateTime.utc(2031, 1, 11, 14, 30)), 'Answer by 14:30 today');
    expect(at(DateTime.utc(2031, 1, 12, 9)), 'Answer by 09:00, 12 Jan');
    expect(at(DateTime.utc(2031, 1, 11, 11)), 'The time to answer is over');
  });
}
