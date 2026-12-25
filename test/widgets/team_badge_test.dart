// The Admin and Dev badges beside a name: only the server's own field draws
// one, it is never pushed out, it is spoken, and a group's admin never gets it.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/services/contact_service.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_row.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/profile/az_profile_header.dart';
import 'package:azaman/widgets/team_badge.dart';

const _longName = 'a_very_long_username_that_never_fits_on_one_line';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 360,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: child),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

void main() {
  group('the value', () {
    test('only the two known values are a badge', () {
      expect(TeamBadge.parse('ADMIN'), TeamBadge.admin);
      expect(TeamBadge.parse('DEV'), TeamBadge.dev);
      for (final other in [null, '', 'admin', 'SUPPORT', 'MEMBER', true, 1]) {
        expect(TeamBadge.parse(other), isNull, reason: '$other');
      }
    });

    test('every person the server sends keeps it', () {
      const person = {
        'id': 7,
        'username': 'esi',
        'teamBadge': 'DEV',
        'createdAt': '2026-01-10T00:00:00Z',
      };
      expect(PublicProfile.fromJson(person).badge, TeamBadge.dev);
      expect(ChatProfileFriend.fromJson(person).badge, TeamBadge.dev);
      expect(
        MatchedContact.fromDiscoverJson(const {
          'azamanId': 'AZM-000000042',
          'displayName': 'Esi',
          'teamBadge': 'ADMIN',
        }).badge,
        TeamBadge.admin,
      );
      expect(
        RecentContact.fromJson({
          'friendshipId': 'f1',
          'userId': 7,
          'username': 'esi',
          'teamBadge': 'ADMIN',
        }).badge,
        TeamBadge.admin,
      );
      expect(
        parseAzamanIdLookup({
          'user': {
            'azamanId': 'AZM-000000042',
            'displayName': 'Esi',
            'teamBadge': 'DEV',
          },
        }).badge,
        TeamBadge.dev,
      );
      expect(
        InboxEntry.fromFriend({'friendshipId': 'f1', 'friend': person}).badge,
        TeamBadge.dev,
      );
    });

    test('a message keeps it from history, from a socket and in a copy', () {
      ChatMessage read(Map<String, dynamic> extra) => ChatMessage.fromJson({
        'id': 'm1',
        'senderId': 2,
        'content': 'Hello',
        'createdAt': '2026-12-01T10:00:00Z',
        ...extra,
      }, myUserId: '7');
      final stored = read({
        'sender': {'id': 2, 'username': 'ama', 'teamBadge': 'ADMIN'},
      });
      final live = read({'senderUsername': 'ama', 'senderTeamBadge': 'DEV'});
      expect(stored.senderBadge, TeamBadge.admin);
      expect(live.senderBadge, TeamBadge.dev);
      expect(live.copyWith(text: 'Edited').senderBadge, TeamBadge.dev);
      expect(read({'senderUsername': 'azaman_admin'}).senderBadge, isNull);
    });

    test("running a group is not the Azaman team's badge", () {
      GroupMember read(String role, String? badge) => GroupMember.fromJson({
        'id': 'gm1',
        'userId': 2,
        'role': role,
        'user': {'id': 2, 'username': 'ama', 'teamBadge': badge},
      });
      expect(read('ADMIN', null).badge, isNull);
      expect(read('MEMBER', 'ADMIN').badge, TeamBadge.admin);
      expect(read('MEMBER', 'ADMIN').role, 'MEMBER');
    });

    test('the friends list answers for a chat that has not loaded yet', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final friends = container.read(friendProvider);
      friends.friends = [
        {
          'friendshipId': 'f1',
          'friend': {'id': 7, 'username': 'esi', 'teamBadge': 'ADMIN'},
        },
      ];
      expect(friends.peerOf(7)?.badge, TeamBadge.admin);
      expect(friends.peerOf(8)?.badge, isNull);
    });
  });

  group('the pill', () {
    testWidgets('a long name is cut short and the badge stays whole', (
      tester,
    ) async {
      for (final scale in [1.0, 2.0]) {
        await _pump(
          tester,
          const NameWithTeamBadge(
            badge: TeamBadge.admin,
            ink: Colors.black,
            paper: Colors.white,
            name: Text(_longName),
          ),
          width: 170,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        final word = tester.renderObject<RenderBox>(find.text('Admin'));
        expect(word.size.width, greaterThan(20));
        expect(
          tester.getRect(find.byType(TeamBadgePill)).right,
          lessThanOrEqualTo(170),
        );
        expect(tester.getSize(find.text(_longName)).width, greaterThan(20));
      }
    });

    testWidgets('no badge leaves the name exactly as it was', (tester) async {
      const name = Text('Admin of Azaman');
      await _pump(
        tester,
        const NameWithTeamBadge(
          badge: null,
          ink: Colors.black,
          paper: Colors.white,
          name: name,
        ),
      );
      expect(find.byType(TeamBadgePill), findsNothing);
      expect(
        find.descendant(
          of: find.byType(NameWithTeamBadge),
          matching: find.byType(Row),
        ),
        findsNothing,
      );
    });

    testWidgets('it is spoken as the Azaman team', (tester) async {
      final handle = tester.ensureSemantics();
      for (final badge in TeamBadge.values) {
        await _pump(
          tester,
          TeamBadgePill(badge, ink: Colors.black, paper: Colors.white),
        );
        expect(find.bySemanticsLabel(badge.spoken), findsOneWidget);
        expect(find.bySemanticsLabel(badge.label), findsNothing);
      }
      handle.dispose();
    });

    testWidgets('the word reads on light and on dark', (tester) async {
      const grounds = [
        (ink: Color(0xFF101010), paper: Color(0xFFF7F5F0)),
        (ink: Color(0xFFF5F5F5), paper: Color(0xFF0E0E10)),
      ];
      for (final g in grounds) {
        for (final badge in TeamBadge.values) {
          await _pump(tester, TeamBadgePill(badge, ink: g.ink, paper: g.paper));
          final box = tester.widget<DecoratedBox>(
            find.descendant(
              of: find.byType(TeamBadgePill),
              matching: find.byType(DecoratedBox),
            ),
          );
          final fill = (box.decoration as BoxDecoration).color!;
          final word = tester.widget<Text>(find.text(badge.label)).style!;
          expect(_contrast(fill, word.color!), greaterThan(4.5));
        }
      }
    });
  });

  group('where it shows', () {
    InboxEntry entry({TeamBadge? badge, String title = _longName}) =>
        InboxEntry(
          kind: InboxKind.friend,
          id: 'f1',
          title: title,
          preview: 'Hello',
          lastAt: DateTime(2026, 12, 1, 9),
          friendId: 7,
          badge: badge,
        );
    Widget row(InboxEntry e) =>
        InboxRow(entry: e, onTap: () {}, now: DateTime(2026, 12, 1, 10));

    testWidgets('the chat list draws it and says it', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, row(entry(badge: TeamBadge.admin)), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text('Admin'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('$_longName, Azaman admin')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a name that says Admin draws nothing', (tester) async {
      await _pump(tester, row(entry(title: 'Azaman Admin')));
      expect(find.text('Azaman Admin'), findsOneWidget);
      expect(find.byType(TeamBadgePill), findsNothing);
    });

    testWidgets('a group message draws it beside the sender', (tester) async {
      ChatMessage message(TeamBadge? badge) => ChatMessage(
        id: 'm1',
        localId: 'm1',
        senderId: '2',
        senderUsername: _longName,
        senderBadge: badge,
        isMe: false,
        text: 'Hi',
        kind: MessageKind.text,
        timestamp: DateTime(2026, 12, 1, 10),
        status: MessageStatus.sent,
      );
      await _pump(
        tester,
        PremiumMessageBubble(
          message: message(TeamBadge.dev),
          myUserId: 7,
          showSenderName: true,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Dev'), findsOneWidget);
      await _pump(
        tester,
        PremiumMessageBubble(
          message: message(null),
          myUserId: 7,
          showSenderName: true,
        ),
      );
      expect(find.byType(TeamBadgePill), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a profile draws it beside the name', (tester) async {
      await _pump(
        tester,
        const SingleChildScrollView(
          child: AzProfileHeader(
            seed: 7,
            name: _longName,
            handle: '@esi',
            badge: TeamBadge.dev,
            actions: [],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Dev'), findsOneWidget);
    });
  });
}
