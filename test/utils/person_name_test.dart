import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const automatic = 'member_3f9a01b2c4d5';

  test('the nickname, then the chosen name, then the handle', () {
    final ama = {'displayName': 'Ama Owusu', 'username': automatic};
    expect(PersonName.of(ama, nickname: 'Sis'), 'Sis');
    expect(PersonName.of(ama, nickname: ' '), 'Ama Owusu');
    expect(PersonName.of({'displayName': '', 'username': 'kojo'}), 'kojo');
    expect(PersonName.of({'displayName': null}), isNull);
    expect(PersonName.of(null), isNull);
  });

  test('a handle nobody chose is never shown', () {
    expect(PersonName.handle(automatic), '');
    expect(PersonName.handle('@$automatic'), '');
    expect(PersonName.handle('kojo'), '@kojo');
    expect(PersonName.handle('@kojo'), '@kojo');
    // Chosen by a person, however it begins.
    expect(PersonName.handle('member_ama'), '@member_ama');
    expect(PersonName.handle(null), '');
  });

  test('legacy email and generated name never become a public label', () {
    for (final name in [
      'ama@example.test',
      automatic,
      '@${automatic.toUpperCase()}',
    ]) {
      final profile = {'username': automatic, 'displayName': name};
      expect(PersonName.of(profile), isNull);
      expect(PersonName.of(profile, nickname: 'Sister ❤️'), 'Sister ❤️');
      expect(PersonName.of({...profile, 'username': 'akosua'}), 'akosua');
      expect(User.fromJson({...profile, 'id': '42'}).profileName, isEmpty);
    }
    final row = InboxEntry.fromFriend({
      'friendshipId': 'f1',
      'username': 'ama@example.test',
      'friendUsername': automatic,
      'friend': {
        'id': 7,
        'username': automatic,
        'displayName': 'ama@example.test',
      },
    });
    expect(row.title, 'Unknown');
    expect(row.otherNames, isEmpty);
    expect(PersonName.handle('ama@example.test'), isEmpty);
    expect(PersonName.of({'displayName': 'A @ B'}), 'A @ B');
  });

  test('a chat in the list carries the name', () {
    Map<String, dynamic> chat(String? nickname) => {
      'friendshipId': 'f1',
      'nickname': nickname,
      'friend': {'id': 7, 'username': automatic, 'displayName': 'Ama Owusu'},
    };
    expect(InboxEntry.fromFriend(chat(null)).title, 'Ama Owusu');
    expect(InboxEntry.fromFriend(chat('Sis')).title, 'Sis');
  });

  test('a group knows its people, and who wrote last, by name', () {
    final group = GroupSummary.fromJson({
      'id': 'g1',
      'name': 'Family',
      'members': [
        {
          'id': 'm1',
          'userId': 7,
          'user': {'username': automatic, 'displayName': 'Ama Owusu'},
        },
      ],
      'latestMessage': {
        'id': 'x',
        'messageType': 'TEXT',
        'content': 'On my way',
        'senderId': 7,
        'senderUsername': automatic,
        'senderDisplayName': 'Ama Owusu',
      },
    });
    expect(group.nameOf(7), 'Ama Owusu');
    expect(InboxEntry.groupPreview(group), 'Ama Owusu: On my way');
  });
}
