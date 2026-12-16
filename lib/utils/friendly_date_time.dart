// A readable local date and time for member-facing lists, such as
// "Wed 9 Dec, 4:31 PM". The year is added only when it is not the current one.
// Never the raw DateTime.toString() form ("2026-12-09 16:31:44").

const List<String> _weekdays = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Formats [at] in the device's local time. [now] is the clock used to decide
/// whether the year is shown, so tests can pin it.
String friendlyDateTime(DateTime at, {DateTime? now}) {
  final l = at.toLocal();
  final h12 = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final mm = l.minute.toString().padLeft(2, '0');
  final ampm = l.hour < 12 ? 'AM' : 'PM';
  final year = l.year == (now ?? DateTime.now()).year ? '' : ' ${l.year}';
  return '${_weekdays[l.weekday - 1]} ${l.day} ${_months[l.month - 1]}$year, '
      '$h12:$mm $ampm';
}
