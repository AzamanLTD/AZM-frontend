import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/screens/settings/choices/server_choices.dart';

/// Who something is open to, by the server's own names.
enum Who {
  everyone('EVERYONE', 'Everyone'),
  friends('FRIENDS', 'Friends'),
  friendsOfFriends('FRIENDS_OF_FRIENDS', 'Friends of friends'),
  closeFriends('CLOSE_FRIENDS', 'Close friends'),
  nobody('NOBODY', 'Nobody');

  const Who(this.wire, this.words);

  final String wire;
  final String words;

  static Who read(Object? wire) => values.firstWhere((w) => w.wire == wire);
}

/// The choices that name people, in the order of the page.
enum PrivacyChoice {
  friendRequests([Who.everyone, Who.friendsOfFriends, Who.nobody]),
  groupAdds([Who.everyone, Who.friends, Who.nobody]),
  lastSeen([Who.everyone, Who.friends, Who.nobody]),
  stories([Who.friends, Who.closeFriends, Who.nobody]);

  const PrivacyChoice(this.options);

  final List<Who> options;

  String words(Who who) =>
      this == stories && who == Who.friends ? 'All friends' : who.words;
}

@immutable
class PrivacyChoices {
  const PrivacyChoices({required this.who, required this.readMarks});

  factory PrivacyChoices.fromJson(Map<String, dynamic> json) => PrivacyChoices(
    who: {for (final c in PrivacyChoice.values) c: Who.read(json[c.name])},
    readMarks: json['readMarks'] as bool,
  );

  final Map<PrivacyChoice, Who> who;
  final bool readMarks;

  Who operator [](PrivacyChoice choice) => who[choice]!;
}

class PrivacyChoicesNotifier extends ServerChoices<PrivacyChoices> {
  static const readMarks = 'readMarks';

  @override
  String get path => '/users/me/privacy-choices';

  @override
  PrivacyChoices read(Map<String, dynamic> data) =>
      PrivacyChoices.fromJson(data);

  @override
  Object? at(PrivacyChoices value, String key) => key == readMarks
      ? value.readMarks
      : value[PrivacyChoice.values.byName(key)];

  Future<void> choose(PrivacyChoice choice, Who who) =>
      save(choice.name, who, {choice.name: who.wire});

  Future<void> setReadMarks(bool on) => save(readMarks, on, {readMarks: on});
}

final privacyChoicesProvider =
    NotifierProvider.autoDispose<
      PrivacyChoicesNotifier,
      Choices<PrivacyChoices>
    >(PrivacyChoicesNotifier.new);
