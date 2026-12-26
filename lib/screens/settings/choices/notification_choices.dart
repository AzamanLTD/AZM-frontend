import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/choices/server_choices.dart';

/// What a person can be told about, by the server's own names. Security is not
/// here: it is always on.
enum NoticeKind {
  messages('Messages'),
  friends('Friends and stories'),
  orders('Orders and bookings'),
  payments('Payments and receipts'),
  work('Work shifts'),
  news('News and offers');

  const NoticeKind(this.title);

  final String title;

  IconData get icon => switch (this) {
    messages => HugeIconsStroke.bubbleChat,
    friends => HugeIconsStroke.userMultiple,
    orders => HugeIconsStroke.shoppingBag01,
    payments => HugeIconsStroke.invoice03,
    work => HugeIconsStroke.briefcase01,
    news => HugeIconsStroke.megaphone01,
  };
}

/// "22:00" and "07:00", as the server keeps them.
typedef QuietTimes = ({String from, String until});

@immutable
class NotificationChoices {
  const NotificationChoices({
    required this.push,
    required this.kinds,
    this.messageText,
    required this.quiet,
    required this.times,
    required this.timeZone,
    required this.letThrough,
  });

  /// Only what the server says it keeps: a kind it does not name has no row.
  factory NotificationChoices.fromJson(Map<String, dynamic> json) {
    final kinds = json['kinds'] as Map;
    final quiet = json['quietHours'] as Map;
    final allow = quiet['allow'];
    return NotificationChoices(
      push: json['pushEnabled'] as bool,
      kinds: {
        for (final kind in NoticeKind.values)
          if (kinds[kind.name] is bool) kind: kinds[kind.name] as bool,
      },
      messageText: json['messageText'] is bool
          ? json['messageText'] as bool
          : null,
      quiet: quiet['enabled'] as bool,
      times: (from: quiet['start'] as String, until: quiet['end'] as String),
      timeZone: quiet['timeZone'] as String?,
      letThrough: {
        for (final kind in NoticeKind.values)
          if (allow is Map && allow[kind.name] == true) kind,
      },
    );
  }

  final bool push;
  final Map<NoticeKind, bool> kinds;

  /// A message notice carries the words, not only who wrote. Null when this
  /// server has no such choice.
  final bool? messageText;
  final bool quiet;
  final QuietTimes times;
  final String? timeZone;

  /// Kinds the person let through quiet hours on an older page.
  final Set<NoticeKind> letThrough;
}

class NotificationChoicesNotifier extends ServerChoices<NotificationChoices> {
  static const push = 'push';
  static const messageText = 'messageText';
  static const quiet = 'quiet';
  static const times = 'times';

  @override
  String get path => '/users/me/notification-choices';

  @override
  NotificationChoices read(Map<String, dynamic> data) =>
      NotificationChoices.fromJson(data);

  @override
  Object? at(NotificationChoices value, String key) => switch (key) {
    push => value.push,
    messageText => value.messageText,
    quiet => value.quiet,
    times => value.times,
    _ => value.kinds[NoticeKind.values.byName(key)],
  };

  Future<void> setPush(bool on) => save(push, on, {'pushEnabled': on});

  Future<void> setKind(NoticeKind kind, bool on) => save(kind.name, on, {
    'kinds': {kind.name: on},
  });

  Future<void> setMessageText(bool on) =>
      save(messageText, on, {messageText: on});

  /// [timeZone] is the phone's own, so the hours are the person's hours. The
  /// server keeps the one it has when the phone does not say.
  Future<void> setQuiet(bool on, {String? timeZone}) => save(quiet, on, {
    'quietHours': {'enabled': on, 'timeZone': ?timeZone},
  });

  Future<void> setTimes(QuietTimes to, {String? timeZone}) => save(times, to, {
    'quietHours': {'start': to.from, 'end': to.until, 'timeZone': ?timeZone},
  });
}

final notificationChoicesProvider =
    NotifierProvider.autoDispose<
      NotificationChoicesNotifier,
      Choices<NotificationChoices>
    >(NotificationChoicesNotifier.new);

/// "22:00" as "10 pm", "07:30" as "7:30 am".
String clockWords(String time) {
  final parts = time.split(':');
  final hour = int.tryParse(parts.first);
  final minute = parts.length > 1 ? int.tryParse(parts[1]) : null;
  if (hour == null || minute == null) return '—';
  final h = hour % 12 == 0 ? 12 : hour % 12;
  final m = minute == 0 ? '' : ':${'$minute'.padLeft(2, '0')}';
  return '$h$m ${hour < 12 ? 'am' : 'pm'}';
}

/// "10 pm and 7 am", after "Between".
String timesWords(QuietTimes times) =>
    '${clockWords(times.from)} and ${clockWords(times.until)}';
