/// How often, in words, for the server's own name of it. A name this build
/// does not know is shown as it came.
String frequencyName(String frequency) => switch (frequency) {
  'DAILY' => 'Daily',
  'WEEKLY' => 'Weekly',
  'BIWEEKLY' => 'Every two weeks',
  'MONTHLY' => 'Monthly',
  'ON_DAY_OF_MONTH' => 'On a day of the month',
  _ => frequency,
};
